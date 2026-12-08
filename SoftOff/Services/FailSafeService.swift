import CoreGraphics
import Foundation

@MainActor
final class FailSafeService: ObservableObject {
    @Published var restoreOnQuit: Bool {
        didSet { defaults.set(restoreOnQuit, forKey: Keys.restoreOnQuit) }
    }

    @Published var restoreOnUnplug: Bool {
        didSet { defaults.set(restoreOnUnplug, forKey: Keys.restoreOnUnplug) }
    }

    /// When true, soft-disconnects attempt permanent configure (opt-in, brittle).
    @Published var keepAcrossRestarts: Bool {
        didSet { defaults.set(keepAcrossRestarts, forKey: Keys.keepAcrossRestarts) }
    }

    /// Seconds before risky display changes auto-restore unless user confirms.
    @Published var riskyAutoRestoreSeconds: Int {
        didSet { defaults.set(riskyAutoRestoreSeconds, forKey: Keys.riskyAutoRestoreSeconds) }
    }

    var isArmed: Bool { restoreOnQuit || restoreOnUnplug }

    private let defaults: UserDefaults

    private enum Keys {
        static let restoreOnQuit = "failSafe.restoreOnQuit"
        static let restoreOnUnplug = "failSafe.restoreOnUnplug"
        static let keepAcrossRestarts = "failSafe.keepAcrossRestarts"
        static let riskyAutoRestoreSeconds = "failSafe.riskyAutoRestoreSeconds"
        static let watchdogRunning = "failSafe.watchdogRunning"
        static let lastSoftOffIDs = "failSafe.lastSoftOffIDs"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.restoreOnQuit = defaults.object(forKey: Keys.restoreOnQuit) as? Bool ?? true
        self.restoreOnUnplug = defaults.object(forKey: Keys.restoreOnUnplug) as? Bool ?? true
        self.keepAcrossRestarts = defaults.bool(forKey: Keys.keepAcrossRestarts)
        let timeout = defaults.object(forKey: Keys.riskyAutoRestoreSeconds) as? Int ?? 12
        self.riskyAutoRestoreSeconds = max(5, min(timeout, 60))
    }

    func markRuntimeStarted(currentSoftOffIDs: Set<CGDirectDisplayID>) {
        defaults.set(true, forKey: Keys.watchdogRunning)
        saveSoftOffSnapshot(currentSoftOffIDs)
    }

    func markRuntimeHeartbeat(currentSoftOffIDs: Set<CGDirectDisplayID>) {
        saveSoftOffSnapshot(currentSoftOffIDs)
    }

    /// Returns IDs that may need restore because previous run exited uncleanly.
    func recoverCrashIfNeeded(displayService: DisplayService) {
        let wasRunning = defaults.bool(forKey: Keys.watchdogRunning)
        guard wasRunning else { return }

        let persisted = defaults.array(forKey: Keys.lastSoftOffIDs) as? [Int] ?? []
        let ids = persisted.map { CGDirectDisplayID($0) }
        if !ids.isEmpty {
            displayService.restore(ids: ids, permanent: false)
        } else {
            displayService.restoreAllSoftOffs(permanent: false)
        }

        defaults.set(false, forKey: Keys.watchdogRunning)
        defaults.removeObject(forKey: Keys.lastSoftOffIDs)
    }

    func handleAppWillTerminate(displayService: DisplayService) {
        if restoreOnQuit {
            displayService.restoreAllSoftOffs(permanent: false)
        }
        defaults.set(false, forKey: Keys.watchdogRunning)
        defaults.removeObject(forKey: Keys.lastSoftOffIDs)
    }

    func handleDisplayUnplug(displayService: DisplayService) {
        guard restoreOnUnplug else { return }
        displayService.restoreAllSoftOffs(permanent: false)
    }

    private func saveSoftOffSnapshot(_ ids: Set<CGDirectDisplayID>) {
        defaults.set(ids.map { Int($0) }, forKey: Keys.lastSoftOffIDs)
    }
}
