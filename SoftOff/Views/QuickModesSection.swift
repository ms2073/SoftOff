import SwiftUI

struct QuickModesSection: View {
    let selected: DeskMode
    let enabled: Bool
    let onSelect: (DeskMode) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("MODES")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)

            HStack(spacing: 6) {
                ForEach(DeskMode.quickModes) { mode in
                    ModeButton(
                        mode: mode,
                        isSelected: selected == mode,
                        isEnabled: enabled
                    ) {
                        onSelect(mode)
                    }
                }
            }
        }
    }
}

private struct ModeButton: View {
    let mode: DeskMode
    let isSelected: Bool
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: mode.symbolName)
                    .font(.system(size: 14, weight: .semibold))
                Text(mode.title)
                    .font(.caption2.weight(.medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .scaleEffect(isSelected ? 1.0 : 0.99)
        .accessibilityLabel(mode.statusTitle)
    }
}
