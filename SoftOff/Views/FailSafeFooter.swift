import AppKit
import SwiftUI

struct FailSafeFooter: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()

            Toggle("Restore soft-offs on quit", isOn: Binding(
                get: { appModel.failSafe.restoreOnQuit },
                set: { appModel.failSafe.restoreOnQuit = $0 }
            ))
            .toggleStyle(.checkbox)
            .font(.caption)

            Toggle("Restore when displays unplug", isOn: Binding(
                get: { appModel.failSafe.restoreOnUnplug },
                set: { appModel.failSafe.restoreOnUnplug = $0 }
            ))
            .toggleStyle(.checkbox)
            .font(.caption)

            HStack {
                SettingsLink {
                    Text("Settings…")
                }
                .font(.caption)

                Spacer()

                Button("Quit SoftOff") {
                    NSApplication.shared.terminate(nil)
                }
                .font(.caption)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .padding(.top, 2)
        }
    }
}
