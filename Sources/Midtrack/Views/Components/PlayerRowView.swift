import MidtrackKit
import SwiftUI

/// One player card row modeled after `song-seeker`'s `item_app.xml`:
/// - App icon + live playing dot
/// - Player name + status subtitle (`Default · 25%`, `Custom · 20–60%`, `· Excluded`, `· Off`)
/// - Customize rule button (`slider.horizontal.3`) opening `PlayerRuleEditorSheet`
/// - Scope switch when in `Only these` or `Except` mode
struct PlayerRowView: View {
    var model: AppModel
    let player: String

    @State private var isHovering = false

    private var isPlayingNow: Bool { model.activePlayer == player }
    private var hasCustomRule: Bool { model.hasCustomRule(for: player) }
    private var isAllowed: Bool { model.isPlayerAllowed(player) }

    private var isChecked: Bool {
        switch model.scopeMode {
        case .all: return true
        case .selected: return model.selectedPlayers.contains(player)
        case .excluded: return model.excludedPlayers.contains(player)
        }
    }

    private var scopeToggleBinding: Binding<Bool> {
        Binding(
            get: { isChecked },
            set: { checked in
                switch model.scopeMode {
                case .selected:
                    model.setPlayerSelected(player, selected: checked)
                case .excluded:
                    model.setPlayerExcluded(player, excluded: checked)
                case .all:
                    break
                }
            }
        )
    }

    private var subtitleText: String {
        let cfg = model.config(for: player)
        let compact = SeekLogic.compactModeLabel(cfg)
        var parts = [hasCustomRule ? "Custom · \(compact)" : "Default · \(compact)"]
        if isPlayingNow { parts.append("Playing") }
        switch model.scopeMode {
        case .all:
            break
        case .selected where !isChecked:
            parts.append("Off")
        case .excluded where isChecked:
            parts.append("Excluded")
        default:
            break
        }
        return parts.joined(separator: " · ")
    }

    private var subtitleColor: Color {
        if !isAllowed { return MidtrackTheme.statusWarning }
        if hasCustomRule { return MidtrackTheme.primary }
        return MidtrackTheme.onSurfaceVariant
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                PlayerIconView(playerName: player, size: 34)
                if isPlayingNow {
                    Circle()
                        .fill(MidtrackTheme.statusOn)
                        .overlay(Circle().strokeBorder(MidtrackTheme.card, lineWidth: 1.5))
                        .frame(width: 10, height: 10)
                        .offset(x: 2, y: 2)
                }
            }
            .opacity(isAllowed ? 1 : 0.55)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(player)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isAllowed ? MidtrackTheme.onSurface : MidtrackTheme.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if isPlayingNow {
                        StatusPillView(
                            text: "Playing",
                            tint: MidtrackTheme.statusOn,
                            background: MidtrackTheme.statusOnContainer,
                            showDot: true
                        )
                    }
                }

                Text(subtitleText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(subtitleColor)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                model.openPlayerRuleEditor(for: player)
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hasCustomRule ? MidtrackTheme.onPrimaryContainer : MidtrackTheme.onSurfaceVariant)
                    .frame(width: 30, height: 30)
                    .background(
                        Circle()
                            .fill(hasCustomRule ? MidtrackTheme.primaryContainer : MidtrackTheme.surfaceHigh)
                    )
            }
            .buttonStyle(.plain)
            .help("Customize jump rule for \(player)")
            .accessibilityLabel("Customize jump rule for \(player)")

            if model.scopeMode != .all {
                Toggle(
                    model.scopeMode == .selected ? "Include \(player)" : "Exclude \(player)",
                    isOn: scopeToggleBinding
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(model.scopeMode == .excluded ? MidtrackTheme.amber : MidtrackTheme.primary)
                .help(model.scopeMode == .selected
                      ? (isChecked ? "Selected — Midtrack jumps tracks in \(player)." : "Off — turn on to jump tracks in \(player).")
                      : (isChecked ? "Excluded — \(player) is left untouched." : "Turn on to exclude \(player) from Auto-jump."))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isHovering ? MidtrackTheme.surfaceHigh.opacity(0.65) : MidtrackTheme.card)
                .strokeBorder(MidtrackTheme.outlineVariant.opacity(0.7), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture {
            if model.scopeMode == .all {
                model.openPlayerRuleEditor(for: player)
            }
        }
        .contextMenu {
            Button("Customize Jump Rule…") {
                model.openPlayerRuleEditor(for: player)
            }
            if hasCustomRule {
                Button("Reset to Global Default") {
                    model.clearPlayerRule(for: player)
                }
            }
            if model.scopeMode == .selected {
                Button(isChecked ? "Remove from Only These" : "Add to Only These") {
                    model.setPlayerSelected(player, selected: !isChecked)
                }
            } else if model.scopeMode == .excluded {
                Button(isChecked ? "Stop Excluding \(player)" : "Exclude \(player)") {
                    model.setPlayerExcluded(player, excluded: !isChecked)
                }
            }
            Divider()
            Button("New A-B Loop for \(player)…") {
                model.openNewLoopEditor(prefillPlayer: player)
            }
            Divider()
            Button("Remove from List", role: .destructive) {
                model.removePlayer(player)
            }
        }
    }
}
