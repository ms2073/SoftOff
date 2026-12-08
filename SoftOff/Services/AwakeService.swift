import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// SoftOff Awake module — open-lid keep-awake + lid-closed stay-awake with safety defaults.
///
/// Open-lid uses IOPM assertions (no admin).
/// Lid-closed uses `pmset disablesleep` via a privileged helper — stubbed until helper lands.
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

    /// Privileged lid-closed path not wired yet.
    @Published private(set) var lidClosedHelperAvailable = false

    private var assertionID: IOPMAssertionID = 0
    private var openLidTimer: Task<Void, Never>?
    private var lidClosedTimer: Task<Void, Never>?
    private let defaults: UserDefaults

    private enum Keys {
        static let openLidDuration = "awake.openLidDuration"
        static let lidClosedACOnly = "awake.lidClosedACOnly"
        static let batteryFloor = "awake.batteryFloor"
        static let lidClosedMaxMinutes = "awake.lidClosedMaxMinutes"
        static let restoreSleepOnQuit = "awake.restoreSleepOnQuit"
        static let uncleanAwake = "awake.uncleanActive"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedDuration = defaults.object(forKey: Keys.openLidDuration) as? Int
        self.openLidDuration = OpenLidDuration(rawValue: storedDuration ?? 30) ?? .minutes30
        self.lidClosedACOnly = defaults.object(forKey: Keys.lidClosedACOnly) as? Bool ?? true
        self.batteryFloorPercent = defaults.object(forKey: Keys.batteryFloor) as? Int ?? 20
        let maxMinutes = defaults.object(forKey: Keys.lidClosedMaxMinutes) as? Int ?? 60
        self.lidClosedMaxMinutes = min(180, max(15, maxMinutes))
        self.restoreSleepOnQuit = defaults.object(forKey: Keys.restoreSleepOnQuit) as? Bool ?? true

        // TODO(Awake): Probe privileged helper / SMJobBless for pmset disablesleep.
        lidClosedHelperAvailable = false

        recoverUncleanExitIfNeeded()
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

    // MARK: - Lid closed (pmset stub)

    @discardableResult
    func setLidClosedAwake(_ enabled: Bool) -> Bool {
        if enabled {
            guard lidClosedHelperAvailable else {
                lastError = "Lid-closed awake needs the SoftOff helper (not installed yet)"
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

            // TODO(Awake): Call privileged helper → `pmset -a disablesleep 1` with lease.
            lastError = "Lid-closed helper not wired"
            return false
        } else {
            // TODO(Awake): Helper → `pmset -a disablesleep 0`
            lidClosedActive = false
            lidClosedEndsAt = nil
            lidClosedTimer?.cancel()
            lidClosedTimer = nil
            clearUncleanIfIdle()
            lastError = nil
            return true
        }
    }

    /// Simulated enable for UI/preview when helper is missing — never touches pmset.
    func previewArmLidClosedUI() {
        lidClosedActive = false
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
        stopAll()
        defaults.set(false, forKey: Keys.uncleanAwake)
        // TODO(Awake): Ensure helper cleared SleepDisabled even if assertions already released.
    }

    private func recoverUncleanExitIfNeeded() {
        guard defaults.bool(forKey: Keys.uncleanAwake) else { return }
        // Best-effort: release any stale local assertion state and clear unclean flag.
        stopOpenLidAssertion()
        openLidActive = false
        lidClosedActive = false
        defaults.set(false, forKey: Keys.uncleanAwake)
        // TODO(Awake): Ask helper to force `disablesleep 0` after crash.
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
        // Lightweight heuristic via IOPowerSources; default true if unknown so AC-only can still gate when readable.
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
