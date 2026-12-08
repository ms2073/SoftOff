import AppKit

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
                // Give SwiftUI a tick to settle before ImageRenderer.
                try? await Task.sleep(nanoseconds: 150_000_000)
                SnapshotExporter.exportIfRequested()
            }
        }
    }
}
