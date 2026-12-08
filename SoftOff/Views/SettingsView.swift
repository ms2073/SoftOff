import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        TabView {
            Form {
                Toggle("Launch at login", isOn: .constant(false))
                    .disabled(true)
                Text("TODO: SMAppService login item")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle(
                    "Keep soft-offs across restarts",
                    isOn: Binding(
                        get: { appModel.failSafe.keepAcrossRestarts },
                        set: { appModel.failSafe.keepAcrossRestarts = $0 }
                    )
                )
                Text("Off by default. Uses permanent display configure when SPI is wired.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .tabItem { Label("General", systemImage: "gearshape") }

            Form {
                Toggle(
                    "Restore on quit / crash path",
                    isOn: Binding(
                        get: { appModel.failSafe.restoreOnQuit },
                        set: { appModel.failSafe.restoreOnQuit = $0 }
                    )
                )
                Toggle(
                    "Restore when externals unplug",
                    isOn: Binding(
                        get: { appModel.failSafe.restoreOnUnplug },
                        set: { appModel.failSafe.restoreOnUnplug = $0 }
                    )
                )
            }
            .padding()
            .tabItem { Label("Fail-safe", systemImage: "shield") }

            Form {
                ForEach(appModel.hotkeys.bindings) { binding in
                    LabeledContent(binding.label, value: binding.shortcutDisplay)
                }
                LabeledContent("Open panel", value: appModel.hotkeys.panelShortcutDisplay)
                Text("TODO: Remappable global hotkeys")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .tabItem { Label("Hotkeys", systemImage: "keyboard") }
        }
    }
}
