import SwiftUI

/// Primary SoftOff panel: Modes → Displays → Profiles → Awake → Fail-safe.
struct MenuBarPanel: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            StatusStrip(
                mode: appModel.currentMode,
                softOffCount: appModel.softOffCount,
                failSafeArmed: appModel.failSafe.isArmed,
                awakeSummary: appModel.awake.statusSummary
            )

            QuickModesSection(selected: appModel.currentMode, enabled: appModel.canControlDisplays) { mode in
                withAnimation(.easeOut(duration: 0.12)) {
                    appModel.requestApplyMode(mode)
                }
            }

            Divider()

            DisplayListSection()

            Divider()

            ProfilesSection()

            Divider()

            AwakeSection()

            if let message = appModel.statusMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            FailSafeFooter()
        }
        .padding(12)
        .frame(width: 328)
        .onAppear { appModel.refresh() }
        .alert("Risk confirmation", isPresented: Binding(
            get: { appModel.pendingRiskConfirmation != nil },
            set: { if !$0 { appModel.cancelRiskAction() } }
        ), presenting: appModel.pendingRiskConfirmation) { _ in
            Button("Cancel", role: .cancel) { appModel.cancelRiskAction() }
            Button("Proceed", role: .destructive) { appModel.confirmRiskAction() }
        } message: { pending in
            Text("\(pending.title)\n\n\(pending.message)")
        }
        .alert("Keep this state?", isPresented: Binding(
            get: { appModel.pendingAutoRestoreCheck != nil },
            set: { if !$0 { appModel.confirmKeepCurrentState() } }
        ), presenting: appModel.pendingAutoRestoreCheck) { pending in
            Button("Restore now", role: .destructive) { appModel.restoreNowFromSafetyPrompt() }
            Button("Keep off") { appModel.confirmKeepCurrentState() }
        } message: { pending in
            Text("\(pending.message)")
        }
        .alert("SoftOff Error", isPresented: Binding(
            get: { appModel.errorAlert != nil },
            set: { if !$0 { appModel.errorAlert = nil } }
        )) {
            Button("OK", role: .cancel) { appModel.errorAlert = nil }
        } message: {
            Text(appModel.errorAlert ?? "Unknown error")
        }
    }
}

#Preview("MenuBarPanel") {
    MenuBarPanel()
        .environmentObject(
            AppModel(displayService: DisplayService(usePreviewFixtures: true))
        )
}
