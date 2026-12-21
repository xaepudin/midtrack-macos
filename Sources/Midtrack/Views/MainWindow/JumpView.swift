import MidtrackKit
import SwiftUI

/// Self-contained Auto-Jump studio modeled after `song-seeker`'s Jump tab:
/// - Conditional error / global-pause / idle banner
/// - Auto-jump master card + clickable Last jump footer
/// - Hero interactive 44-bar WaveformScrubberView + exact value popover + presets
/// - Inline Apps & Scope summary card (`All` · `Only these` · `Except`)
/// - Playback behavior (Auto-next) and Playback safety (Guardrails)
struct JumpView: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                attentionBanner
                autoJumpCard
                waveformStageCard
                appsScopeCard
                playbackBehaviorCard
                guardrailsCard
            }
            .padding(20)
            .frame(maxWidth: 660, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    // MARK: - Conditional Attention Banner

    @ViewBuilder
    private var attentionBanner: some View {
        if let error = model.errorMessage {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .foregroundStyle(MidtrackTheme.error)
                    .font(.body)
                VStack(alignment: .leading, spacing: 4) {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(MidtrackTheme.onSurface)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Log") { model.openLog() }
                        .controlSize(.small)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(MidtrackTheme.errorContainer)
            )
        } else if model.masterPaused {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "pause.circle.fill")
                    .foregroundStyle(MidtrackTheme.statusWarning)
                    .font(.title3)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Midtrack is paused")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(MidtrackTheme.onSurface)
                    Text("Resume Midtrack so Auto-jump and A-B loops run automatically.")
                        .font(.caption)
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                }

                Spacer(minLength: 8)

                Button("Resume") {
                    model.masterPaused = false
                }
                .buttonStyle(.borderedProminent)
                .tint(MidtrackTheme.primary)
                .controlSize(.small)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(MidtrackTheme.statusWarningContainer)
                    .strokeBorder(MidtrackTheme.statusWarning.opacity(0.35), lineWidth: 1)
            )
        } else if let hint = model.hintMessage {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "waveform.badge.exclamationmark")
                    .foregroundStyle(MidtrackTheme.statusWarning)
                    .font(.body)
                Text(hint)
                    .font(.callout)
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .midtrackCard(padding: 14)
        }
    }

    // MARK: - Auto-Jump Card + Last Jump Footer

    private var autoJumpCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto-jump")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(MidtrackTheme.onSurface)

                    Button {
                        model.selectedSection = .players
                    } label: {
                        Text(model.autoJumpSubtitle)
                            .font(.callout)
                            .foregroundStyle(
                                model.scopeNeedsWarning && model.effectiveJumpEnabled
                                    ? MidtrackTheme.statusWarning
                                    : MidtrackTheme.onSurfaceVariant
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Open Players to manage app scope and per-app rules")
                }

                Spacer(minLength: 8)

                Toggle("Enable Auto-jump", isOn: $model.enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(MidtrackTheme.primary)
                    .help("Toggle automatic jumping on track changes (⇧⌘J)")
            }

            Divider()
                .overlay(MidtrackTheme.outlineVariant)

            Button {
                model.selectedSection = .activity
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                    Text(model.lastJumpText)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant.opacity(0.6))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("View recent jumps, A-B loops, and skip reasons in Activity")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackCard(padding: 16)
    }

    // MARK: - Hero Interactive Waveform Stage

    private var waveformStageCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            JumpRuleEditor(
                mode: $model.settings.mode,
                absoluteSeconds: $model.settings.absoluteSeconds,
                relativePercent: $model.settings.relativePercent,
                randomMin: $model.settings.randomMin,
                randomMax: $model.settings.randomMax,
                compact: false
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackCard(padding: 18)
    }

    // MARK: - Inline Apps & Scope Card

    private var appsScopeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Apps")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(MidtrackTheme.primary)
                Spacer()
                StudioBadgePill(
                    text: model.scopeBadgeText,
                    foreground: model.scopeNeedsWarning ? MidtrackTheme.statusWarning : MidtrackTheme.onPrimaryContainer,
                    background: model.scopeNeedsWarning ? MidtrackTheme.statusWarningContainer : MidtrackTheme.primaryContainer
                )
            }

            StudioSegmentedPicker(
                options: ScopeMode.allCases,
                selection: $model.scopeMode,
                title: { $0.title },
                systemImage: { $0.systemImage }
            )

            Text(model.scopeSummaryText)
                .font(.callout)
                .foregroundStyle(model.scopeNeedsWarning ? MidtrackTheme.statusWarning : MidtrackTheme.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                model.selectedSection = .players
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Choose apps & per-app rules")
                        .font(.callout.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .foregroundStyle(MidtrackTheme.onPrimaryContainer)
                .background(
                    Capsule().fill(MidtrackTheme.primaryContainer.opacity(0.85))
                )
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackCard(padding: 16)
    }

    // MARK: - Playback Behavior Card

    private var playbackBehaviorCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Playback behavior")
                .font(.callout.weight(.bold))
                .foregroundStyle(MidtrackTheme.primary)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Also jump on natural track end")
                        .font(.body.weight(.medium))
                        .foregroundStyle(MidtrackTheme.onSurface)
                    Text("Jump when a song finishes and advances automatically, not just manual skips.")
                        .font(.caption)
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                }
                Spacer(minLength: 8)
                Toggle("Also jump on natural track end", isOn: $model.settings.seekOnAutoNext)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(MidtrackTheme.primary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackCard(padding: 16)
    }

    // MARK: - Playback Safety (Guardrails) Card

    private var guardrailsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Playback safety")
                .font(.callout.weight(.bold))
                .foregroundStyle(MidtrackTheme.primary)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Enable guardrails")
                        .font(.body.weight(.medium))
                        .foregroundStyle(MidtrackTheme.onSurface)
                    Text("Skip short tracks and keep jumps away from the outro.")
                        .font(.caption)
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                }

                Spacer(minLength: 12)

                Toggle("Enable guardrails", isOn: $model.settings.guardrailsEnabled.animation(.easeOut(duration: 0.18)))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(MidtrackTheme.primary)
            }

            if model.settings.guardrailsEnabled {
                Divider()
                    .overlay(MidtrackTheme.outlineVariant)

                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("Minimum track length")
                                .font(.callout)
                                .foregroundStyle(MidtrackTheme.onSurface)
                            Spacer()
                            Text(model.settings.minDurationSeconds == 0
                                 ? "Off"
                                 : SeekLogic.format(Double(model.settings.minDurationSeconds)))
                                .font(.callout.weight(.bold).monospacedDigit())
                                .foregroundStyle(MidtrackTheme.primary)
                        }
                        Slider(value: $model.minDurationSecondsDouble, in: 0...300)
                            .tint(MidtrackTheme.primary)
                            .accessibilityLabel("Minimum track length")
                            .help("Skip tracks shorter than this length. Set to 0 to disable.")
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("Maximum jump cap")
                                .font(.callout)
                                .foregroundStyle(MidtrackTheme.onSurface)
                            Spacer()
                            Text((model.settings.maxTargetPercent <= 0 || model.settings.maxTargetPercent >= 100)
                                 ? "No cap"
                                 : "\(model.settings.maxTargetPercent)%")
                                .font(.callout.weight(.bold).monospacedDigit())
                                .foregroundStyle(MidtrackTheme.primary)
                        }
                        Slider(value: $model.maxTargetPercentSliderValue, in: 30...100)
                            .tint(MidtrackTheme.primary)
                            .accessibilityLabel("Maximum jump cap")
                            .help("Cap jumps so they never land past this percentage of a track. Drag to 100% for no cap.")
                    }
                }
            }

            Text("Tracks with no known length (live streams & ads) are always skipped in Percent/Random mode.")
                .font(.caption)
                .foregroundStyle(MidtrackTheme.onSurfaceVariant)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackCard(padding: 16)
    }
}
