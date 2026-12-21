import MidtrackKit
import SwiftUI

/// Modal sheet for customizing a single player's Auto-jump rule (Mode, Target via
/// `WaveformScrubberView` + presets + exact popover, and Auto-next toggle).
/// Writes through live on every change, matching `song-seeker`'s `AppRuleBottomSheet`.
struct PlayerRuleEditorSheet: View {
    var model: AppModel
    let player: String

    @Environment(\.dismiss) private var dismiss

    @State private var draft: PlayerRule

    init(model: AppModel, player: String) {
        self.model = model
        self.player = player
        let effective = model.config(for: player)
        _draft = State(initialValue: PlayerRule(from: effective))
    }

    private var hasCustomRule: Bool {
        model.hasCustomRule(for: player)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(spacing: 12) {
                PlayerIconView(playerName: player, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(player)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(MidtrackTheme.onSurface)
                    Text(hasCustomRule ? "Custom rule active" : "Inheriting global default")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(hasCustomRule ? MidtrackTheme.primary : MidtrackTheme.onSurfaceVariant)
                }
                Spacer()
            }

            // Shared waveform stage
            JumpRuleEditor(
                mode: $draft.mode,
                absoluteSeconds: $draft.absoluteSeconds,
                relativePercent: $draft.relativePercent,
                randomMin: $draft.randomMin,
                randomMax: $draft.randomMax,
                compact: false
            )
            .midtrackCard(padding: 16)

            // Auto-next override
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Also jump on natural track end")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(MidtrackTheme.onSurface)
                    Text("Jump when a song finishes automatically in \(player).")
                        .font(.caption)
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                }
                Spacer()
                Toggle("Also jump on natural track end", isOn: $draft.seekOnAutoNext)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(MidtrackTheme.primary)
            }
            .midtrackCard(padding: 14)

            // Footer
            HStack {
                if hasCustomRule {
                    Button("Reset to default") {
                        model.clearPlayerRule(for: player)
                        dismiss()
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(MidtrackTheme.error)
                }
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(MidtrackTheme.primary)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(MidtrackTheme.canvas)
        .onChange(of: draft) { _, updated in
            model.setPlayerRule(updated, for: player)
        }
    }
}
