import SwiftUI

/// Compact semantic status pill used in toolbars, Now Playing, and Diagnostics.
struct StatusPillView: View {
    let text: String
    let tint: Color
    var showDot: Bool = true

    var body: some View {
        HStack(spacing: 5) {
            if showDot {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .foregroundStyle(.primary)
        .background(
            Capsule()
                .fill(tint.opacity(0.14))
                .strokeBorder(tint.opacity(0.28), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}
