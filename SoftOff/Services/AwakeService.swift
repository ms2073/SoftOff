import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// SoftOff Awake module — open-lid keep-awake + lid-closed stay-awake with safety defaults.
///
/// Open-lid uses IOPM assertions (no admin).
/// Lid-closed uses `pmset disablesleep` via SoftOffAwakeHelper (LaunchDaemon + lease socket).
@MainActor
final class AwakeService: ObservableObject {
    enum OpenLidDuration: Int, CaseIterable, Identifiable {
        case minutes15 = 15
        case minutes30 = 30
        case minutes60 = 60
        case indefinite = 0

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .minutes15: return "15m"
            case .minutes30: return "30m"
            case .minutes60: return "60m"
            case .indefinite: return "Until quit"
            }
        }
    }

    @Published private(set) var openLidActive = false
    @Published private(set) var lidClosedActive = false
    @Published var openLidDuration: OpenLidDuration {
        didSet { defaults.set(openLidDuration.rawValue, forKey: Keys.openLidDuration) }
    }

    @Published var lidClosedACOnly: Bool {
        didSet { defaults.set(lidClosedACOnly, forKey: Keys.lidClosedACOnly) }
    }

    @Published var batteryFloorPercent: Int {
        didSet { defaults.set(batteryFloorPercent, forKey: Keys.batteryFloor) }
    }

    @Published var lidClosedMaxMinutes: Int {
        didSet { defaults.set(lidClosedMaxMinutes, forKey: Keys.lidClosedMaxMinutes) }
    }

    @Published var restoreSleepOnQuit: Bool {
        didSet { defaults.set(restoreSleepOnQuit, forKey: Keys.restoreSleepOnQuit) }
    }

    @Published var lastError: String?
    @Published private(set) var openLidEndsAt: Date?
    @Published private(set) var lidClosedEndsAt: Date?

    /// True when the privileged helper answers ping (installed + running).
    @Published private(set) var lidClosedHelperAvailable = false
    @Published private(set) var helperInstalledOnDisk = false
    @Published private(set) var helperBusy = false

    private var assertionID: IOPMAssertionID = 0
    private var openLidTimer: Task<Void, Never>?
    private var lidClosedTimer: Task<Void, Never>?
    private var renewTask: Task<Void, Never>?
    private var probeTask: Task<Void, Never>?
    private let defaults: UserDefaults
    private let helper: AwakeHelperClient

    private enum Keys {
        static let openLidDuration = "awake.openLidDuration"
        static let lidClosedACOnly = "awake.lidClosedACOnly"
        static let batteryFloor = "awake.batteryFloor"
        static let lidClosedMaxMinutes = "awake.lidClosedMaxMinutes"
        static let restoreSleepOnQuit = "awake.restoreSleepOnQuit"
        static let uncleanAwake = "awake.uncleanActive"
    }

    init(defaults: UserDefaults = .standard, helper: AwakeHelperClient? = nil) {
        self.defaults = defaults
        self.helper = helper ?? AwakeHelperClient()

        let storedDuration = defaults.object(forKey: Keys.openLidDuration) as? Int
        self.openLidDuration = OpenLidDuration(rawValue: storedDuration ?? 30) ?? .minutes30
        self.lidClosedACOnly = defaults.object(forKey: Keys.lidClosedACOnly) as? Bool ?? true
        self.batteryFloorPercent = defaults.object(forKey: Keys.batteryFloor) as? Int ?? 20
        let maxMinutes = defaults.object(forKey: Keys.lidClosedMaxMinutes) as? Int ?? 60
        self.lidClosedMaxMinutes = min(180, max(15, maxMinutes))
        self.restoreSleepOnQuit = defaults.object(forKey: Keys.restoreSleepOnQuit) as? Bool ?? true

        refreshHelperAvailability()
        recoverUncleanExitIfNeeded()
        startHelperProbe()
    }

    var statusSummary: String? {
        if lidClosedActive { return "Lid-closed awake" }
        if openLidActive {
            if let openLidEndsAt {
                let mins = max(1, Int(openLidEndsAt.timeIntervalSinceNow / 60))
                return "Keep awake · \(mins)m left"
            }
            return "Keep awake"
        }
        return nil
    }

    var bagHeatWarning: String {
        "Don’t leave the Mac in a bag while awake — heat risk. SoftOff restores normal sleep on quit."
    }

    var helperStatusLabel: String {
        if lidClosedHelperAvailable { return "Helper installed · running" }
        if helperInstalledOnDisk { return "Helper installed · not running" }
        if helper.bundledHelperURL() != nil { return "Helper not installed" }
        return "Helper binary missing from app"
    }

    func refreshHelperAvailability() {
        helperInstalledOnDisk = helper.isInstalledOnDisk
        lidClosedHelperAvailable = helper.isReachable
        if !lidClosedHelperAvailable && lidClosedActive {
            // Lease will expire in the daemon; mirror UI.
            lidClosedActive = false
            lidClosedEndsAt = nil
            stopRenewLoop()
            clearUncleanIfIdle()
        }
    }

    // MARK: - Helper install

    func installHelper() {
        helperBusy = true
        lastError = nil
        defer { helperBusy = false }
        do {
            try helper.installHelper()
            refreshHelperAvailability()
            if !lidClosedHelperAvailable {
                lastError = "Installed, but helper is not reachable yet — retry in a moment"
            }
        } catch {
            lastError = error.localizedDescription
            refreshHelperAvailability()
        }
    }

    func uninstallHelper() {
        helperBusy = true
        lastError = nil
        defer { helperBusy = false }
        // Always clear sleep-disable before removing the daemon.
        _ = setLidClosedAwake(false)
        do {
            try helper.uninstallHelper()
            lidClosedHelperAvailable = false
            helperInstalledOnDisk = false
        } catch {
            lastError = error.localizedDescription
            refreshHelperAvailability()
        }
    }

    // MARK: - Open lid (IOPM)

    @discardableResult
    func setOpenLidAwake(_ enabled: Bool, allowIndefinite: Bool = false) -> Bool {
        if enabled {
            if openLidDuration == .indefinite && !allowIndefinite {
                lastError = "Confirm indefinite keep-awake in the prompt"
                return false
            }
            stopOpenLidAssertion()
            let name = "SoftOff Open-Lid Awake" as CFString
            let type = kIOPMAssertionTypePreventUserIdleSystemSleep as CFString
            let status = IOPMAssertionCreateWithName(
                type,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                name,
                &assertionID
            )
            guard status == kIOReturnSuccess else {
                lastError = "Could not create keep-awake assertion (\(status))"
                openLidActive = false
                return false
            }
            openLidActive = true
            defaults.set(true, forKey: Keys.uncleanAwake)
            scheduleOpenLidTimeout()
            lastError = nil
            return true
        } else {
            stopOpenLidAssertion()
            openLidActive = false
            openLidEndsAt = nil
            clearUncleanIfIdle()
            lastError = nil
            return true
        }
    }

    // MARK: - Lid closed (privileged helper)

    @discardableResult
    func setLidClosedAwake(_ enabled: Bool) -> Bool {
        if enabled {
            refreshHelperAvailability()
            guard lidClosedHelperAvailable else {
                lastError = "Install the SoftOff Awake helper in Settings → Awake"
                return false
            }
            if lidClosedACOnly && !isOnACPower() {
                lastError = "Lid-closed awake is AC-only (safe default)"
                return false
            }
            if batteryPercent() <= batteryFloorPercent {
                lastError = "Battery at/under \(batteryFloorPercent)% floor"
                return false
            }

            let maxMinutes = min(180, max(15, lidClosedMaxMinutes))
            let request = AwakeHelperRequest(
                cmd: .enable,
                leaseSeconds: AwakeHelperConst.defaultLeaseSeconds,
                maxSeconds: maxMinutes * 60,
                requireAC: lidClosedACOnly,
                batteryFloor: batteryFloorPercent
            )
            do {
                let response = try helper.send(request)
                guard response.ok else {
                    lastError = response.message
                    lidClosedActive = false
                    return false
                }
                lidClosedActive = true
                if let ends = response.sessionEndsAt {
                    lidClosedEndsAt = Date(timeIntervalSince1970: ends)
                } else {
                    lidClosedEndsAt = Date().addingTimeInterval(TimeInterval(maxMinutes * 60))
                }
                defaults.set(true, forKey: Keys.uncleanAwake)
                startRenewLoop()
                scheduleLidClosedUITimeout(maxMinutes: maxMinutes)
                lastError = nil
                return true
            } catch {
                lastError = error.localizedDescription
                lidClosedActive = false
                return false
            }
        } else {
            stopRenewLoop()
            lidClosedTimer?.cancel()
            lidClosedTimer = nil
            lidClosedEndsAt = nil
            if helper.isReachable {
                do {
                    let response = try helper.send(.init(cmd: .disable))
                    if !response.ok {
                        lastError = response.message
                    } else {
                        lastError = nil
                    }
                } catch {
                    // Best-effort: lease expiry still clears disablesleep.
                    lastError = "Could not reach helper to clear sleep-disable; lease will expire"
                }
            }
            lidClosedActive = false
            clearUncleanIfIdle()
            return true
        }
    }

    func stopAll(reason: String? = nil) {
        _ = setOpenLidAwake(false)
        _ = setLidClosedAwake(false)
        if let reason {
            lastError = reason
        }
    }

    func handleAppWillTerminate() {
        guard restoreSleepOnQuit else { return }
        stopRenewLoop()
        // Prefer explicit disable so sleep restores immediately (not after lease).
        if helper.isReachable {
            _ = try? helper.send(.init(cmd: .disable))
        }
        stopOpenLidAssertion()
        openLidActive = false
        lidClosedActive = false
        lidClosedEndsAt = nil
        defaults.set(false, forKey: Keys.uncleanAwake)
    }

    // MARK: - Private

    private func recoverUncleanExitIfNeeded() {
        guard defaults.bool(forKey: Keys.uncleanAwake) else { return }
        stopOpenLidAssertion()
        openLidActive = false
        // Ask helper to force-clear disablesleep after crash / forced quit.
        if helper.isReachable {
            _ = try? helper.send(.init(cmd: .disable))
        }
        lidClosedActive = false
        lidClosedEndsAt = nil
        defaults.set(false, forKey: Keys.uncleanAwake)
    }

    private func startHelperProbe() {
        probeTask?.cancel()
        probeTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.refreshHelperAvailability()
                }
            }
        }
    }

    private func startRenewLoop() {
        renewTask?.cancel()
        renewTask = Task { [weak self] in
            // Renew at half the lease window.
            let interval = UInt64(max(5, AwakeHelperConst.defaultLeaseSeconds / 2)) * 1_000_000_000
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: interval)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.renewLeaseOrStop()
                }
            }
        }
    }

    private func stopRenewLoop() {
        renewTask?.cancel()
        renewTask = nil
    }

    private func renewLeaseOrStop() {
        guard lidClosedActive else {
            stopRenewLoop()
            return
        }
        do {
            let response = try helper.send(.init(
                cmd: .renew,
                leaseSeconds: AwakeHelperConst.defaultLeaseSeconds
            ))
            if !response.ok {
                lidClosedActive = false
                lidClosedEndsAt = nil
                stopRenewLoop()
                clearUncleanIfIdle()
                lastError = "Lid-closed awake ended: \(response.message)"
            } else if let ends = response.sessionEndsAt {
                lidClosedEndsAt = Date(timeIntervalSince1970: ends)
            }
        } catch {
            // Daemon watchdog clears on missed lease; mirror UI.
            lidClosedActive = false
            lidClosedEndsAt = nil
            stopRenewLoop()
            clearUncleanIfIdle()
            lastError = "Lost helper connection — sleep restore via lease expiry"
        }
    }

    private func scheduleLidClosedUITimeout(maxMinutes: Int) {
        lidClosedTimer?.cancel()
        let seconds = maxMinutes * 60
        lidClosedTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.lidClosedActive else { return }
                _ = self.setLidClosedAwake(false)
                self.lastError = "Lid-closed awake reached \(maxMinutes)m max"
            }
        }
    }

    private func scheduleOpenLidTimeout() {
        openLidTimer?.cancel()
        openLidEndsAt = nil
        guard openLidDuration != .indefinite else { return }
        let seconds = openLidDuration.rawValue * 60
        openLidEndsAt = Date().addingTimeInterval(TimeInterval(seconds))
        openLidTimer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                _ = self?.setOpenLidAwake(false)
                self?.lastError = nil
            }
        }
    }

    private func stopOpenLidAssertion() {
        openLidTimer?.cancel()
        openLidTimer = nil
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
    }

    private func clearUncleanIfIdle() {
        if !openLidActive && !lidClosedActive {
            defaults.set(false, forKey: Keys.uncleanAwake)
        }
    }

    private func isOnACPower() -> Bool {
        let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for source in list {
            if let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
               let state = desc[kIOPSPowerSourceStateKey] as? String {
                return state == kIOPSACPowerValue
            }
        }
        return true
    }

    private func batteryPercent() -> Int {
        let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] ?? []
        for source in list {
            if let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
               let cap = desc[kIOPSCurrentCapacityKey] as? Int {
                return cap
            }
        }
        return 100
    }
}
