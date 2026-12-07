import AppKit
import SwiftUI

extension View {
    /// Restrained native macOS inset surface for grouping controls cleanly.
    func midtrackCard(padding: CGFloat = 16, cornerRadius: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }

    /// Subtle inner surface used inside the compact menu bar popover.
    func midtrackInset(padding: CGFloat = 12, cornerRadius: CGFloat = 10) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            )
    }
}

/// Renders a resolved macOS app icon for a player name, with a clean SF Symbol fallback.
struct PlayerIconView: View {
    let playerName: String
    var size: CGFloat = 20

    var body: some View {
        if let image = AppIconCache.shared.icon(for: playerName) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: size * 0.22))
                .accessibilityHidden(true)
        } else {
            Image(systemName: "music.note.house.fill")
                .font(.system(size: size * 0.56, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
                .background(
                    Color.primary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                )
                .accessibilityHidden(true)
        }
    }
}

/// One-click chip displaying the active player and toggling whether Midtrack jumps or ignores it.
struct PlayerToggleChip: View {
    let playerName: String
    let isActive: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                PlayerIconView(playerName: playerName, size: 15)
                Text(playerName)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: isActive ? "checkmark.circle.fill" : "slash.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isActive ? Color.green : Color.orange)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(isActive ? Color.primary : Color.secondary)
            .background(
                Capsule()
                    .fill(backgroundFill)
                    .strokeBorder(borderColor, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(isActive
              ? "\(playerName) is active. Click to ignore tracks from \(playerName)."
              : "\(playerName) is ignored. Click to resume jumping tracks from \(playerName).")
        .accessibilityLabel("\(playerName), \(isActive ? "active" : "ignored")")
        .accessibilityHint(isActive ? "Click to ignore this player" : "Click to activate this player")
    }

    private var backgroundFill: Color {
        if !isActive {
            return Color.orange.opacity(isHovering ? 0.20 : 0.12)
        }
        return Color.primary.opacity(isHovering ? 0.10 : 0.06)
    }

    private var borderColor: Color {
        if !isActive {
            return Color.orange.opacity(0.35)
        }
        return Color.primary.opacity(isHovering ? 0.14 : 0.08)
    }
}
