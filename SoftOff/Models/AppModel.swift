import AppKit
import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    struct RiskConfirmation: Identifiable {
        let id = UUID()
        let title: String
        let message: String
        let action: () -> Void
    }

    struct AutoRestoreCheck: Identifiable {
        let id = UUID()
        let displayIDs: [CGDirectDisplayID]
        let seconds: Int
        let message: String
    }

    let displayService: DisplayService
    let failSafe: FailSafeService
    let profiles: ProfileStore
    let hotkeys: HotkeyService
    let awake: AwakeService

    @Published var currentMode: DeskMode = .extend
    @Published var statusMessage: String?
    @Published var errorAlert: String?
    @Published var pendingRiskConfirmation: RiskConfirmation?
    @Published var pendingAutoRestoreCheck: AutoRestoreCheck?

    var softOffCount: Int { displayService.softOffCount }

    private var autoRestoreTask: Task<Void, Never>?

    init(
        displayService: DisplayService? = nil,
        failSafe: FailSafeService? = nil,
        profiles: ProfileStore? = nil,
        hotkeys: HotkeyService? = nil,
        awake: AwakeService? = nil
    ) {
        let displays = displayService ?? DisplayService()
        self.displayService = displays
        self.failSafe = failSafe ?? FailSafeService()
        self.profiles = profiles ?? ProfileStore()
        self.hotkeys = hotkeys ?? HotkeyService()
        self.awake = awake ?? AwakeService()

        self.displayService.onPotentialUnsafeUnplug = { [weak self] in
            guard let self else { return }
            self.failSafe.handleDisplayUnplug(displayService: self.displayService)
            self.statusMessage = "Display unplug detected — restored"
            self.refresh()
        }

        self.failSafe.recoverCrashIfNeeded(displayService: displays)
        self.failSafe.markRuntimeStarted(currentSoftOffIDs: displays.softOffIDs)

        self.hotkeys.registerAll { [weak self] mode in
            guard let self else { return }
            self.requestApplyMode(mode)
        }

        self.currentMode = displays.inferredMode

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.autoRestoreTask?.cancel()
                self.hotkeys.unregisterAll()
                self.awake.handleAppWillTerminate()
                self.failSafe.handleAppWillTerminate(displayService: self.displayService)
            }
        }
    }

    var softDisconnectUnavailableMessage: String? { displayService.availabilityMessage }
    var canControlDisplays: Bool { displayService.isSoftDisconnectEnabled || isPreviewMode }

    private var isPreviewMode: Bool {
        ProcessInfo.processInfo.arguments.contains("-previewFixtures")
            || ProcessInfo.processInfo.environment["SOFTOFF_PREVIEW"] == "1"
    }

    func refresh() {
        displayService.refresh()
        currentMode = displayService.inferredMode
        failSafe.markRuntimeHeartbeat(currentSoftOffIDs: displayService.softOffIDs)
    }

    func requestApplyMode(_ mode: DeskMode) {
        guard canControlDisplays else {
            showError(displayService.availabilityMessage ?? "Soft-disconnect unavailable")
            return
        }

        if mode == .externalsOnly {
            pendingRiskConfirmation = RiskConfirmation(
                title: "Switch to Externals only?",
                message: "SoftOff will turn off the built-in display. If the external disconnects, fail-safe will restore displays.",
                action: { [weak self] in self?.applyMode(mode) }
            )
            return
        }

        applyMode(mode)
    }

    func applyMode(_ mode: DeskMode) {
        let before = displayService.softOffIDs
        let ok = displayService.applyMode(mode, permanent: failSafe.keepAcrossRestarts)
        currentMode = displayService.inferredMode

        if ok {
            statusMessage = nil
            evaluateRiskPostChange(before: before)
        } else {
            showError(displayService.lastError ?? "Failed to apply mode")
        }

        failSafe.markRuntimeHeartbeat(currentSoftOffIDs: displayService.softOffIDs)
    }

    func requestToggleDisplay(_ display: DisplayInfo) {
        guard canControlDisplays else {
            showError(displayService.availabilityMessage ?? "Soft-disconnect unavailable")
            return
        }

        let currentlyOn = display.isEnabled && !display.isSoftOff
        if currentlyOn && display.isBuiltIn {
            pendingRiskConfirmation = RiskConfirmation(
                title: "Turn off built-in display?",
                message: "This is a risky operation. SoftOff will auto-restore after \(failSafe.riskyAutoRestoreSeconds)s unless you confirm it is stable.",
                action: { [weak self] in self?.toggleDisplay(display) }
            )
            return
        }

        toggleDisplay(display)
    }

    func toggleDisplay(_ display: DisplayInfo) {
        let before = displayService.softOffIDs
        let currentlyOn = display.isEnabled && !display.isSoftOff
        let ok = displayService.setEnabled(!currentlyOn, for: display.id, permanent: failSafe.keepAcrossRestarts)

        currentMode = displayService.inferredMode
        if ok {
            statusMessage = nil
            evaluateRiskPostChange(before: before)
        } else {
            showError(displayService.lastError ?? "Failed to toggle display")
        }

        failSafe.markRuntimeHeartbeat(currentSoftOffIDs: displayService.softOffIDs)
    }

    func applyProfile(_ profile: DeskProfile) {
        let before = displayService.softOffIDs
        profiles.apply(profile, displayService: displayService)
        currentMode = displayService.inferredMode
        statusMessage = "Applied \(profile.name)"
        evaluateRiskPostChange(before: before)
        failSafe.markRuntimeHeartbeat(currentSoftOffIDs: displayService.softOffIDs)
    }

    func saveCurrentProfile(name: String) {
        profiles.saveCurrent(name: name, from: displayService.displays)
    }

    func confirmRiskAction() {
        let action = pendingRiskConfirmation?.action
        pendingRiskConfirmation = nil
        action?()
    }

    func cancelRiskAction() {
        pendingRiskConfirmation = nil
    }

    func confirmKeepCurrentState() {
        autoRestoreTask?.cancel()
        autoRestoreTask = nil
        pendingAutoRestoreCheck = nil
        statusMessage = "Risky operation confirmed"
    }

    func restoreNowFromSafetyPrompt() {
        autoRestoreTask?.cancel()
        autoRestoreTask = nil
        guard let pending = pendingAutoRestoreCheck else { return }
        displayService.restore(ids: pending.displayIDs, permanent: false)
        pendingAutoRestoreCheck = nil
        refresh()
        statusMessage = "Displays restored"
    }

    func setHotkey(_ keyCode: UInt32, for mode: DeskMode) {
        let ok = hotkeys.setKey(keyCode, for: mode)
        if !ok {
            showError("That hotkey is already assigned to another mode")
        }
    }

    @discardableResult
    func setOpenLidAwake(_ enabled: Bool, allowIndefinite: Bool = false) -> Bool {
        let ok = awake.setOpenLidAwake(enabled, allowIndefinite: allowIndefinite)
        if ok {
            statusMessage = enabled ? awake.statusSummary : "Keep awake off"
        } else if let err = awake.lastError {
            showError(err)
        }
        return ok
    }

    @discardableResult
    func setLidClosedAwake(_ enabled: Bool) -> Bool {
        let ok = awake.setLidClosedAwake(enabled)
        if ok {
            statusMessage = enabled ? "Lid-closed awake on" : "Lid-closed awake off"
        } else if let err = awake.lastError {
            showError(err)
        }
        return ok
    }

    func installAwakeHelper() {
        awake.installHelper()
        if awake.lidClosedHelperAvailable {
            statusMessage = "Awake helper installed"
        } else if let err = awake.lastError {
            showError(err)
        }
    }

    func uninstallAwakeHelper() {
        awake.uninstallHelper()
        if !awake.helperInstalledOnDisk {
            statusMessage = "Awake helper uninstalled"
        } else if let err = awake.lastError {
            showError(err)
        }
    }

    private func evaluateRiskPostChange(before: Set<CGDirectDisplayID>) {
        let riskyNewSoftOff = displayService.softOffIDs.subtracting(before)
        guard !riskyNewSoftOff.isEmpty else { return }

        let displayNames = displayService.displays
            .filter { riskyNewSoftOff.contains($0.id) }
            .map(\.name)
            .joined(separator: ", ")

        let seconds = failSafe.riskyAutoRestoreSeconds
        pendingAutoRestoreCheck = AutoRestoreCheck(
            displayIDs: Array(riskyNewSoftOff),
            seconds: seconds,
            message: "\(displayNames.isEmpty ? "Display" : displayNames) set to soft-off. Auto-restore in \(seconds)s unless confirmed."
        )

        autoRestoreTask?.cancel()
        autoRestoreTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            guard !Task.isCancelled else { return }
            guard let pending = self.pendingAutoRestoreCheck else { return }
            self.displayService.restore(ids: pending.displayIDs, permanent: false)
            self.pendingAutoRestoreCheck = nil
            self.refresh()
            self.statusMessage = "Auto-restored after safety timeout"
        }
    }

    private func showError(_ message: String) {
        statusMessage = message
        errorAlert = message
    }
}
