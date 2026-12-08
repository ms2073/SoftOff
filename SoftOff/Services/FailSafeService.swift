import Foundation
import Combine

/// Safe defaults: restore soft-offs on quit / crash / unplug.
@MainActor
final class FailSafeService: ObservableObject {
    @Published var restoreOnQuit: Bool {
        didSet { defaults.set(restoreOnQuit, forKey: Keys.restoreOnQuit) }
    }

    @Published var restoreOnUnplug: Bool {
        didSet { defaults.set(restoreOnUnplug, forKey: Keys.restoreOnUnplug) }
    }

    /// When true, soft-disconnects use permanent configure (opt-in; off by default).
    @Published var keepAcrossRestarts: Bool {
        didSet { defaults.set(keepAcrossRestarts, forKey: Keys.keepAcrossRestarts) }
    }

    var isArmed: Bool { restoreOnQuit || restoreOnUnplug }

    private let defaults: UserDefaults

    private enum Keys {
        static let restoreOnQuit = "failSafe.restoreOnQuit"
        static let restoreOnUnplug = "failSafe.restoreOnUnplug"
        static let keepAcrossRestarts = "failSafe.keepAcrossRestarts"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.restoreOnQuit = defaults.object(forKey: Keys.restoreOnQuit) as? Bool ?? true
        self.restoreOnUnplug = defaults.object(forKey: Keys.restoreOnUnplug) as? Bool ?? true
        self.keepAcrossRestarts = defaults.bool(forKey: Keys.keepAcrossRestarts)
    }

    /// Call from AppDelegate / termination path.
    func handleAppWillTerminate(displayService: DisplayService) {
        guard restoreOnQuit else { return }
        displayService.restoreAllSoftOffs()
    }

    /// Call when the last external disappears while built-in is soft-off.
    func handleDisplayUnplug(displayService: DisplayService) {
        guard restoreOnUnplug else { return }
        // TODO(SPI): Detect “no usable external remains” via reconfiguration callback.
        displayService.restoreAllSoftOffs()
    }
}
