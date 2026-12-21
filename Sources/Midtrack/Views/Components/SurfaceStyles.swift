import AppKit
import SwiftUI

extension View {
    /// Midtrack Studio tonal card surface with subtle border and continuous corners.
    func midtrackCard(padding: CGFloat = 16, cornerRadius: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(MidtrackTheme.card)
                    .strokeBorder(MidtrackTheme.outlineVariant.opacity(0.7), lineWidth: 1)
            )
    }

    /// Elevated tonal inset used inside cards and the compact menu bar popover.
    func midtrackInset(padding: CGFloat = 12, cornerRadius: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(MidtrackTheme.surfaceHigh.opacity(0.75))
                    .strokeBorder(MidtrackTheme.outlineVariant.opacity(0.6), lineWidth: 1)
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
                .font(.system(size: size * 0.54, weight: .medium))
                .foregroundStyle(MidtrackTheme.primary)
                .frame(width: size, height: size)
                .background(
                    MidtrackTheme.primaryContainer.opacity(0.65),
                    in: RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                )
                .accessibilityHidden(true)
        }
    }
}

/// Studio pill badge for counts, scope status, or loop ranges.
struct StudioBadgePill: View {
    let text: String
    var foreground: Color = MidtrackTheme.onPrimaryContainer
    var background: Color = MidtrackTheme.primaryContainer
    var dotColor: Color? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.caption.weight(.semibold).monospacedDigit())
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .foregroundStyle(foreground)
        .background(Capsule().fill(background))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// Studio preset / filter chip with crisp hover feedback.
struct StudioChipButton: View {
    let label: String
    let isSelected: Bool
    var systemImage: String? = nil
    var tint: Color = MidtrackTheme.primary
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(label)
                    .font(.caption.weight(isSelected ? .semibold : .medium).monospacedDigit())
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? MidtrackTheme.onPrimary : MidtrackTheme.onSurface)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? tint : (isHovering ? MidtrackTheme.surfaceHighest : MidtrackTheme.surfaceHigh))
                    .strokeBorder(
                        isSelected ? tint : MidtrackTheme.outlineVariant.opacity(isHovering ? 1 : 0.7),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

/// Studio segmented bar mirroring `song-seeker`'s pill-shaped segmented toggle group.
struct StudioSegmentedPicker<Option: Hashable & Identifiable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var systemImage: ((Option) -> String?)? = nil
    var compact: Bool = false

    @State private var hovered: Option?

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let isSelected = selection == option
                let isHovered = hovered == option
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        selection = option
                    }
                } label: {
                    HStack(spacing: 5) {
                        if let icon = systemImage?(option) {
                            Image(systemName: icon)
                                .font(.system(size: compact ? 11 : 12, weight: .semibold))
                        }
                        Text(title(option))
                            .font((compact ? Font.caption : Font.callout).weight(.semibold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, compact ? 6 : 8)
                    .padding(.horizontal, 8)
                    .foregroundStyle(isSelected ? MidtrackTheme.onPrimary : MidtrackTheme.onSurface)
                    .background(
                        Capsule()
                            .fill(isSelected
                                  ? MidtrackTheme.primary
                                  : (isHovered ? MidtrackTheme.surfaceHighest : Color.clear))
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hovered = hovering ? option : (hovered == option ? nil : hovered)
                }
            }
        }
        .padding(3)
        .background(Capsule().fill(MidtrackTheme.surfaceHigh))
        .overlay(
            Capsule().strokeBorder(MidtrackTheme.outlineVariant.opacity(0.65), lineWidth: 1)
        )
    }
}
