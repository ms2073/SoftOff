import SwiftUI

struct AwakeSection: View {
    @EnvironmentObject private var appModel: AppModel
    @State private var confirmIndefinite = false
    @State private var confirmLidClosed = false

    private var awake: AwakeService { appModel.awake }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("AWAKE")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)

            Text("Soft-off = display off · Awake = don’t sleep · Clamshell = lid closed + external")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Open lid · Keep awake")
                        .font(.subheadline.weight(.medium))
                    if let ends = awake.openLidEndsAt, awake.openLidActive {
                        Text("Ends \(ends, style: .time)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                Picker("", selection: Binding(
                    get: { awake.openLidDuration },
                    set: { awake.openLidDuration = $0 }
                )) {
                    ForEach(AwakeService.OpenLidDuration.allCases) { duration in
                        Text(duration.title).tag(duration)
                    }
                }
                .labelsHidden()
                .frame(width: 78)
                .disabled(awake.openLidActive)

                AwakePillButton(
                    title: awake.openLidActive ? "On" : "Off",
                    isOn: awake.openLidActive
                ) {
                    if !awake.openLidActive && awake.openLidDuration == .indefinite {
                        confirmIndefinite = true
                    } else {
                        _ = appModel.setOpenLidAwake(!awake.openLidActive)
                    }
                }
            }

            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Lid closed · Stay awake")
                        .font(.subheadline.weight(.medium))
                    if awake.lidClosedActive, let ends = awake.lidClosedEndsAt {
                        Text("Ends \(ends, style: .time) · \(awake.helperStatusLabel)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(awake.lidClosedHelperAvailable
                             ? "AC-only · \(awake.lidClosedMaxMinutes)m max · \(awake.batteryFloorPercent)% floor"
                             : awake.helperStatusLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                AwakePillButton(
                    title: awake.lidClosedActive ? "On" : "Off",
                    isOn: awake.lidClosedActive,
                    disabled: !awake.lidClosedHelperAvailable && !awake.lidClosedActive
                ) {
                    if awake.lidClosedActive {
                        _ = appModel.setLidClosedAwake(false)
                    } else {
                        confirmLidClosed = true
                    }
                }
            }

            if !awake.lidClosedHelperAvailable {
                HStack(spacing: 8) {
                    Button(awake.helperBusy ? "Installing…" : "Install helper…") {
                        awake.installHelper()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(awake.helperBusy)

                    Button("Refresh") {
                        awake.refreshHelperAvailability()
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .disabled(awake.helperBusy)
                }
            }

            Label(awake.bagHeatWarning, systemImage: "thermometer.sun")
                .font(.caption2)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)

            if let err = awake.lastError {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
        }
        .alert("Keep awake until quit?", isPresented: $confirmIndefinite) {
            Button("Cancel", role: .cancel) {}
            Button("Keep awake") { _ = appModel.setOpenLidAwake(true, allowIndefinite: true) }
        } message: {
            Text("Indefinite keep-awake can drain battery overnight. SoftOff still clears it on quit.")
        }
        .alert("Stay awake with lid closed?", isPresented: $confirmLidClosed) {
            Button("Cancel", role: .cancel) {}
            Button("Enable", role: .destructive) { _ = appModel.setLidClosedAwake(true) }
        } message: {
            Text("\(awake.bagHeatWarning)\n\nAC-only: \(awake.lidClosedACOnly ? "On" : "Off") · Max \(awake.lidClosedMaxMinutes)m · Battery floor \(awake.batteryFloorPercent)%.")
        }
    }
}

private struct AwakePillButton: View {
    let title: String
    let isOn: Bool
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isOn ? Color.primary : Color.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(isOn ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(isOn ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.12), lineWidth: 1)
                )
                .opacity(disabled ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}
