import MidtrackKit
import SwiftUI

/// Primary control surface: Now Playing hero deck, Jump Target rules with presets,
/// and opt-in Guardrails.
struct OverviewView: View {
    @Bindable var model: AppModel
    var nowPlaying: NowPlayingState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                warningBanner
                nowPlayingCard
                jumpTargetCard
                guardrailsCard
            }
            .padding(18)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    // MARK: - Conditional Warnings

    @ViewBuilder
    private var warningBanner: some View {
        if let error = model.errorMessage {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .foregroundStyle(.red)
                    .font(.body)
                VStack(alignment: .leading, spacing: 4) {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Log") { model.openLog() }
                        .controlSize(.small)
                }
                Spacer(minLength: 0)
            }
            .midtrackCard(padding: 14)
        } else if let hint = model.hintMessage {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.body)
                Text(hint)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .midtrackCard(padding: 14)
        }
    }

    // MARK: - Now Playing Hero Deck

    private var nowPlayingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if nowPlaying.hasTrack {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(nowPlaying.title)
                            .font(.title3.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(nowPlaying.title)

                        if !nowPlaying.artist.isEmpty {
                            Text(nowPlaying.artist)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer(minLength: 8)

                    if !nowPlaying.app.isEmpty {
                        PlayerToggleChip(
                            playerName: nowPlaying.app,
                            isActive: model.isPlayerActive(nowPlaying.app)
                        ) {
                            model.togglePlayerActive(nowPlaying.app)
                        }
                    }
                }

                TrackTimelineView(
                    elapsed: nowPlaying.elapsed,
                    duration: nowPlaying.duration,
                    marker: nowPlaying.marker,
                    band: nowPlaying.band
                ) { seconds in
                    model.scrub(to: seconds)
                }

                HStack(spacing: 8) {
                    StatusPillView(
                        text: model.statusSummary,
                        tint: statusTint,
                        showDot: true
                    )
                    Spacer(minLength: 0)
                    if !nowPlaying.eligibility.isReady, case .ignoredPlayer = nowPlaying.eligibility {
                        Text("Click player chip to re-enable")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            } else {
                HStack(spacing: 14) {
                    Image(systemName: "waveform")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.tertiary)
                        .frame(width: 44, height: 44)
                        .background(
                            Color.primary.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Nothing Playing")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Text("Start playback in YouTube Music, Spotify, Apple Music, or any player that publishes to macOS Now Playing.")
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackCard(padding: 15)
    }

    private var statusTint: Color {
        if !model.enabled { return .secondary }
        if case .ignoredPlayer = nowPlaying.eligibility { return .orange }
        if model.statusSummary.hasPrefix("Jumped") { return .green }
        if model.statusSummary.hasPrefix("Skipped") { return .orange }
        return .accentColor
    }

    // MARK: - Jump Target Card

    private var jumpTargetCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Jump Target")
                    .font(.headline)
                Spacer()
                Text("First track is a baseline")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            JumpRuleEditor(model: model, compact: false)

            Divider()

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Jump when track finishes naturally")
                        .font(.callout)
                    Text("When off, only tracks you manually skip to are jumped.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Toggle("Jump when track finishes naturally", isOn: $model.settings.seekOnAutoNext)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackCard(padding: 15)
    }

    // MARK: - Guardrails Card

    private var guardrailsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Guardrails")
                        .font(.headline)
                    Text("Skip short clips and prevent jumps from landing in the outro.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                Toggle("Enable guardrails", isOn: $model.settings.guardrailsEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Minimum track length")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(model.settings.minDurationSeconds == 0
                             ? "Off"
                             : SeekLogic.format(Double(model.settings.minDurationSeconds)))
                            .font(.callout.weight(.semibold).monospacedDigit())
                    }
                    Slider(value: $model.minDurationSecondsDouble, in: 0...300)
                        .accessibilityLabel("Minimum track length")
                        .accessibilityValue(model.settings.minDurationSeconds == 0
                                            ? "Off"
                                            : SeekLogic.format(Double(model.settings.minDurationSeconds)))
                        .help("Skip tracks shorter than this length (e.g. ads, intros, or short clips). Set to 0 to disable.")
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Maximum jump ceiling")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(model.settings.maxTargetPercent == 0
                             ? "Off"
                             : "\(model.settings.maxTargetPercent)%")
                            .font(.callout.weight(.semibold).monospacedDigit())
                    }
                    Slider(value: $model.maxTargetPercentDouble, in: 0...100)
                        .accessibilityLabel("Maximum jump ceiling")
                        .accessibilityValue(model.settings.maxTargetPercent == 0
                                            ? "Off"
                                            : "\(model.settings.maxTargetPercent) percent")
                        .help("Cap jumps so they never land past this percentage of a track. Set to 0 to disable.")
                }
            }
            .disabled(!model.settings.guardrailsEnabled)
            .opacity(model.settings.guardrailsEnabled ? 1 : 0.42)

            Text("Live streams and tracks without duration metadata are never jumped.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackCard(padding: 15)
    }
}
