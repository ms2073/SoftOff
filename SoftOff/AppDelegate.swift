import AppKit
import CoreGraphics

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let debug = ProcessInfo.processInfo.arguments.contains("-debugPanel")
            || ProcessInfo.processInfo.environment["SOFTOFF_DEBUG_PANEL"] == "1"
        if debug {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }

        if ProcessInfo.processInfo.arguments.contains("-snapshot") {
            NSApp.setActivationPolicy(.accessory)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 150_000_000)
                SnapshotExporter.exportIfRequested()
            }
        }

        // Emergency restore helper for support / release matrix:
        // SoftOff.app --args -restoreDisplays
        if ProcessInfo.processInfo.arguments.contains("-restoreDisplays") {
            Task { @MainActor in
                Self.forceRestoreAllDisplays()
                fputs("SoftOff: restoreDisplays complete\n", stderr)
                NSApp.terminate(nil)
            }
        }

        // Matrix helper: load, then quit through NSApp so willTerminate restore runs.
        if ProcessInfo.processInfo.arguments.contains("-quitAndRestore") {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 400_000_000)
                NSApp.terminate(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        let defaults = UserDefaults.standard

        // Always try to restore normal sleep policy for Awake module.
        if defaults.object(forKey: "awake.restoreSleepOnQuit") as? Bool ?? true {
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    AwakeService().handleAppWillTerminate()
                }
            } else {
                DispatchQueue.main.sync {
                    AwakeService().handleAppWillTerminate()
                }
            }
        }

        let restoreOnQuit = defaults.object(forKey: "failSafe.restoreOnQuit") as? Bool ?? true
        guard restoreOnQuit else {
            defaults.set(false, forKey: "failSafe.watchdogRunning")
            return
        }
        // Synchronously restore displays before process exit.
        Self.forceRestoreAllDisplays()
        defaults.set(false, forKey: "failSafe.watchdogRunning")
        defaults.removeObject(forKey: "failSafe.lastSoftOffIDs")
    }

    @MainActor
    private static func forceRestoreAllDisplays() {
        let service = DisplayService()
        service.restoreAllSoftOffs(permanent: false)
        for id: CGDirectDisplayID in [1, 2, 3, 4, 5, 6, 7, 8] {
            _ = service.setEnabled(true, for: id, permanent: false)
        }
    }
}
