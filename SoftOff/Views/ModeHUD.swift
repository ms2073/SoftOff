import SwiftUI

/// Compact hotkey HUD — Display Switch–style mode picker without leaving the keyboard.
struct ModeHUD: View {
    let selected: DeskMode
    let onSelect: (DeskMode) -> Void

    var body: some View {
        HStack(spacing: 10) {
            ForEach(DeskMode.quickModes) { mode in
                Button {
                    onSelect(mode)
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: mode.symbolName)
                            .font(.title2)
                        Text(mode.statusTitle)
                            .font(.caption.weight(.medium))
                    }
                    .frame(width: 100, height: 88)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(selected == mode ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 20, y: 8)
    }
}

#Preview {
    ModeHUD(selected: .externalsOnly) { _ in }
        .padding(40)
}
