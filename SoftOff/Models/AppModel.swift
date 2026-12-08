import Foundation
import Combine
import AppKit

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
        self.currentMode = displays.inferredMode

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.failSafe.handleAppWillTerminate(displayService: self.displayService)
            }
        }
    }

    func refresh() {
        displayService.refresh()
        currentMode = displayService.inferredMode
    }

    func applyMode(_ mode: DeskMode) {
        let ok = displayService.applyMode(mode)
        currentMode = displayService.inferredMode
        statusMessage = ok ? nil : displayService.lastError
    }

    func toggleDisplay(_ display: DisplayInfo) {
        let currentlyOn = display.isEnabled && !display.isSoftOff
        _ = displayService.setEnabled(!currentlyOn, for: display.id)
        currentMode = displayService.inferredMode
        statusMessage = displayService.lastError
    }

    func applyProfile(_ profile: DeskProfile) {
        profiles.apply(profile, displayService: displayService)
        currentMode = displayService.inferredMode
        statusMessage = "Applied \(profile.name)"
    }

    func saveCurrentProfile(name: String) {
        profiles.saveCurrent(name: name, from: displayService.displays)
    }
}
