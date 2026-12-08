import SwiftUI

struct DisplayListSection: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("DISPLAYS")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)

            if let unavailable = appModel.softDisconnectUnavailableMessage {
                Label(unavailable, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(appModel.displayService.displays) { display in
                DisplayRow(display: display, isControlEnabled: appModel.canControlDisplays) {
                    appModel.requestToggleDisplay(display)
                } onIdentify: {
                    appModel.displayService.identify(display.id)
                }
            }

            if appModel.displayService.displays.isEmpty {
                Text("No displays detected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct DisplayRow: View {
    let display: DisplayInfo
    let isControlEnabled: Bool
    let onToggle: () -> Void
    let onIdentify: () -> Void

    private var isOn: Bool { display.isEnabled && !display.isSoftOff }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                .font(.system(size: 16, weight: .regular))
                .frame(width: 22)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(display.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    if display.isMain {
                        Text("main")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(display.isSoftOff ? "\(display.resolution) · soft-off" : display.resolution)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button(action: onToggle) {
                Text(isOn ? "On" : "Off")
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
                    .opacity(isControlEnabled ? 1 : 0.45)
            }
            .buttonStyle(.plain)
            .disabled(!isControlEnabled)
            .accessibilityLabel("\(display.name) \(isOn ? "on" : "off")")
            .accessibilityAddTraits(.isButton)
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button("Identify Display", action: onIdentify)
            Button(isOn ? "Soft-off" : "Enable", action: onToggle)
                .disabled(!isControlEnabled)
        }
        .padding(.vertical, 2)
    }
}
