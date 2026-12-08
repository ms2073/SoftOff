import AppKit
import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    let displayService: DisplayService
    let failSafe: FailSafeService
    let profiles: ProfileStore
    let hotkeys: HotkeyService

    @Published var currentMode: DeskMode = .extend
    @Published var statusMessage: String?

    var softOffCount: Int { displayService.softOffCount }

    init(
        displayService: DisplayService? = nil,
        failSafe: FailSafeService? = nil,
        profiles: ProfileStore? = nil,
        hotkeys: HotkeyService? = nil
    ) {
        let displays = displayService ?? DisplayService()
        self.displayService = displays
        self.failSafe = failSafe ?? FailSafeService()
        self.profiles = profiles ?? ProfileStore()
        self.hotkeys = hotkeys ?? HotkeyService()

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
            self.applyMode(mode)
        }

        self.currentMode = displays.inferredMode

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.hotkeys.unregisterAll()
                self.failSafe.handleAppWillTerminate(displayService: self.displayService)
            }
        }
    }

    func refresh() {
        displayService.refresh()
        currentMode = displayService.inferredMode
        failSafe.markRuntimeHeartbeat(currentSoftOffIDs: displayService.softOffIDs)
    }

    func applyMode(_ mode: DeskMode) {
        let ok = displayService.applyMode(mode, permanent: failSafe.keepAcrossRestarts)
        currentMode = displayService.inferredMode
        statusMessage = ok ? nil : displayService.lastError
        failSafe.markRuntimeHeartbeat(currentSoftOffIDs: displayService.softOffIDs)
    }

    func toggleDisplay(_ display: DisplayInfo) {
        let currentlyOn = display.isEnabled && !display.isSoftOff
        _ = displayService.setEnabled(!currentlyOn, for: display.id, permanent: failSafe.keepAcrossRestarts)
        currentMode = displayService.inferredMode
        statusMessage = displayService.lastError
        failSafe.markRuntimeHeartbeat(currentSoftOffIDs: displayService.softOffIDs)
    }

    func applyProfile(_ profile: DeskProfile) {
        profiles.apply(profile, displayService: displayService)
        currentMode = displayService.inferredMode
        statusMessage = "Applied \(profile.name)"
        failSafe.markRuntimeHeartbeat(currentSoftOffIDs: displayService.softOffIDs)
    }

    func saveCurrentProfile(name: String) {
        profiles.saveCurrent(name: name, from: displayService.displays)
    }
}
