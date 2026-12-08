import AppKit
import SwiftUI

@main
struct SoftOffApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appModel: AppModel

    private let wantsDebugPanel: Bool

    init() {
        let useFixtures = ProcessInfo.processInfo.arguments.contains("-previewFixtures")
            || ProcessInfo.processInfo.environment["SOFTOFF_PREVIEW"] == "1"
        wantsDebugPanel = ProcessInfo.processInfo.arguments.contains("-debugPanel")
            || ProcessInfo.processInfo.environment["SOFTOFF_DEBUG_PANEL"] == "1"
        _appModel = StateObject(
            wrappedValue: AppModel(
                displayService: DisplayService(usePreviewFixtures: useFixtures)
            )
        )
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarPanel()
                .environmentObject(appModel)
        } label: {
            MenuBarIcon(mode: appModel.currentMode, softOffCount: appModel.softOffCount)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(appModel)
                .frame(width: 420, height: 320)
        }

        Window("SoftOff", id: "debug-panel") {
            MenuBarPanel()
                .environmentObject(appModel)
                .padding(8)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 360, height: 560)
        .defaultLaunchBehavior(wantsDebugPanel ? .presented : .suppressed)
    }
}

struct MenuBarIcon: View {
    let mode: DeskMode
    let softOffCount: Int

    var body: some View {
        Label {
            Text("SoftOff")
        } icon: {
            Image(systemName: mode.symbolName)
        }
        .help(softOffCount > 0 ? "SoftOff · \(softOffCount) soft-off" : "SoftOff · \(mode.title)")
    }
}
