import SwiftUI

struct StatusStrip: View {
    let mode: DeskMode
    let softOffCount: Int
    let failSafeArmed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(mode.statusTitle)
                    .font(.headline)
                Spacer()
                Text(failSafeArmed ? "Fail-safe · On" : "Fail-safe · Off")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule(style: .continuous)
                            .fill(failSafeArmed ? Color.primary.opacity(0.08) : Color.orange.opacity(0.18))
                    )
                    .foregroundStyle(failSafeArmed ? Color.secondary : Color.orange)
            }

            if softOffCount > 0 {
                Text(softOffCount == 1 ? "1 display soft-off" : "\(softOffCount) displays soft-off")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("All connected displays on")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
