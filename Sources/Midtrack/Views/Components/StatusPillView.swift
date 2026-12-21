import SwiftUI

/// Compact semantic status pill used in toolbars, Now Playing, and Diagnostics.
struct StatusPillView: View {
    let text: String
    let tint: Color
    var background: Color? = nil
    var showDot: Bool = true

    var body: some View {
        HStack(spacing: 5) {
            if showDot {
                Circle()
                    .fill(tint)
                    .frame(width: 6.5, height: 6.5)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 3.5)
        .foregroundStyle(tint)
        .background(
            Capsule()
                .fill(background ?? tint.opacity(0.15))
                .strokeBorder(background == nil ? tint.opacity(0.28) : Color.clear, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}
