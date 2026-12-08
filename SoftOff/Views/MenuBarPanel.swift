import SwiftUI

/// Primary SoftOff panel: Modes → Displays → Profiles → Fail-safe.
struct MenuBarPanel: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            StatusStrip(
                mode: appModel.currentMode,
                softOffCount: appModel.softOffCount,
                failSafeArmed: appModel.failSafe.isArmed
            )

            QuickModesSection(selected: appModel.currentMode) { mode in
                withAnimation(.easeOut(duration: 0.12)) {
                    appModel.applyMode(mode)
                }
            }

            Divider()

            DisplayListSection()

            Divider()

            ProfilesSection()

            if let message = appModel.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            FailSafeFooter()
        }
        .padding(12)
        .frame(width: 328)
        .onAppear { appModel.refresh() }
    }
}

#Preview("MenuBarPanel") {
    MenuBarPanel()
        .environmentObject(
            AppModel(displayService: DisplayService(usePreviewFixtures: true))
        )
}
