import MidtrackKit
import SwiftUI

/// Persistent bottom Now Playing mini-player bar pinned inside `MainWindowView`,
/// modeled after `song-seeker`'s Spotify/YT Music-style dock with live scrub rail,
/// Restart (`0:00`), Set/Edit A-B Loop, and Jump Now / Jump to A controls.
struct NowPlayingDockView: View {
    var model: AppModel
    var nowPlaying: NowPlayingState

    @State private var isHoveringTrack = false

    var body: some View {
        if nowPlaying.hasTrack {
            VStack(spacing: 8) {
                TimelineView(.periodic(from: .now, by: nowPlaying.isPlaying ? 0.5 : 2.0)) { context in
                    TrackTimelineView(
                        elapsed: nowPlaying.estimatedElapsed(at: context.date),
                        duration: nowPlaying.duration,
                        marker: nowPlaying.marker,
                        band: nowPlaying.band,
                        loopBand: nowPlaying.activeLoopBounds,
                        compact: true,
                        showFooter: false
                    ) { seconds in
                        model.scrub(to: seconds)
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        model.openLoopEditorForCurrentTrack()
                    } label: {
                        HStack(spacing: 10) {
                            ZStack(alignment: .bottomTrailing) {
                                PlayerIconView(playerName: nowPlaying.app, size: 34)
                                if nowPlaying.isPlaying {
                                    Circle()
                                        .fill(MidtrackTheme.statusOn)
                                        .overlay(
                                            Circle().strokeBorder(MidtrackTheme.surfaceHigh, lineWidth: 1.5)
                                        )
                                        .frame(width: 10, height: 10)
                                        .offset(x: 2, y: 2)
                                }
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(nowPlaying.title)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(MidtrackTheme.onSurface)
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                Text(subtitleText)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(subtitleColor)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { isHoveringTrack = $0 }
                    .help("Click to set or edit an A-B loop for this track")

                    HStack(spacing: 6) {
                        dockIconButton(
                            systemImage: "arrow.counterclockwise",
                            tooltip: "Restart track from 0:00 (⌘R)",
                            highlighted: false
                        ) {
                            model.restartTrack()
                        }

                        dockIconButton(
                            systemImage: "repeat",
                            tooltip: nowPlaying.isLoopingNow
                                ? "Edit active A-B loop for this track"
                                : "Set A-B loop for this track",
                            highlighted: nowPlaying.isLoopingNow
                        ) {
                            model.openLoopEditorForCurrentTrack()
                        }

                        Button {
                            model.jumpNow()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "forward.end.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(nowPlaying.isLoopingNow ? "Jump to A" : "Jump Now")
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .foregroundStyle(nowPlaying.isLoopingNow ? MidtrackTheme.onAmber : MidtrackTheme.onPrimary)
                            .background(
                                Capsule()
                                    .fill(nowPlaying.isLoopingNow ? MidtrackTheme.amber : MidtrackTheme.primary)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!nowPlaying.eligibility.isReady)
                        .opacity(nowPlaying.eligibility.isReady ? 1 : 0.45)
                        .help(nowPlaying.eligibility.helpText)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 9)
            .padding(.bottom, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isHoveringTrack ? MidtrackTheme.surfaceHighest : MidtrackTheme.surfaceHigh)
                    .strokeBorder(MidtrackTheme.outlineVariant, lineWidth: 1)
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .padding(.top, 4)
        }
    }

    private var subtitleText: String {
        if let activeRange = nowPlaying.activeLoopRangeLabel {
            return "Looping · \(activeRange)"
        }
        if let pausedRange = nowPlaying.pausedMatchingLoopRange {
            return "Loop rule off · \(pausedRange)"
        }
        if nowPlaying.hasCustomPlayerRule, let customLabel = nowPlaying.customRuleLabel {
            var parts = ["Custom · \(customLabel)"]
            if !nowPlaying.app.isEmpty { parts.append(nowPlaying.app) }
            if !nowPlaying.isPlaying { parts.append("Paused") }
            return parts.joined(separator: " · ")
        }
        var parts: [String] = []
        if !nowPlaying.artist.isEmpty { parts.append(nowPlaying.artist) }
        if !nowPlaying.app.isEmpty { parts.append(nowPlaying.app) }
        if !nowPlaying.isPlaying { parts.append("Paused") }
        return parts.isEmpty ? "Now Playing" : parts.joined(separator: " · ")
    }

    private var subtitleColor: Color {
        if nowPlaying.isLoopingNow { return MidtrackTheme.amber }
        if nowPlaying.hasCustomPlayerRule { return MidtrackTheme.primary }
        return MidtrackTheme.onSurfaceVariant
    }

    private func dockIconButton(
        systemImage: String,
        tooltip: String,
        highlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(highlighted ? MidtrackTheme.onAmberContainer : MidtrackTheme.onSurfaceVariant)
                .frame(width: 30, height: 30)
                .background(
                    Circle()
                        .fill(highlighted ? MidtrackTheme.amberContainer : MidtrackTheme.card.opacity(0.65))
                        .strokeBorder(
                            highlighted ? MidtrackTheme.amber.opacity(0.5) : MidtrackTheme.outlineVariant.opacity(0.6),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
        .help(tooltip)
        .accessibilityLabel(tooltip)
    }
}
