import AppKit
import MidtrackKit
import SwiftUI

/// Compact Midtrack Studio menu bar popover (~368pt wide).
struct PanelView: View {
    @Bindable var model: AppModel
    var nowPlaying: NowPlayingState

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    private var globalActiveBinding: Binding<Bool> {
        Binding(
            get: { model.isServiceActive },
            set: { newValue in
                if newValue != model.isServiceActive {
                    model.toggleGlobalActive()
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            nowPlayingDeck
            JumpRuleEditor(
                mode: $model.settings.mode,
                absoluteSeconds: $model.settings.absoluteSeconds,
                relativePercent: $model.settings.relativePercent,
                randomMin: $model.settings.randomMin,
                randomMax: $model.settings.randomMax,
                compact: true
            )
            ruleFootnote
            warningBanner
            Divider().overlay(MidtrackTheme.outlineVariant)
            footer
        }
        .padding(14)
        .frame(width: 368)
        .background(MidtrackTheme.canvas)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { model.uiAppeared() }
        .onDisappear { model.uiDisappeared() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 26, height: 26)
                .opacity(model.isServiceActive ? 1 : 0.5)
                .accessibilityHidden(true)

            Text("Midtrack")
                .font(.headline.weight(.bold))
                .foregroundStyle(MidtrackTheme.onSurface)

            StatusPillView(
                text: model.isServiceActive ? "Active" : "Paused",
                tint: model.isServiceActive ? MidtrackTheme.statusOn : MidtrackTheme.statusOff,
                background: model.isServiceActive ? MidtrackTheme.statusOnContainer : MidtrackTheme.surfaceHigh,
                showDot: true
            )

            Spacer(minLength: 6)

            Toggle("Enable Midtrack", isOn: globalActiveBinding)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(MidtrackTheme.primary)
                .help(model.isServiceActive
                      ? "Pause Midtrack globally (keeps Auto-jump and A-B loop switches intact)."
                      : "Resume Midtrack.")
        }
    }

    // MARK: - Now Playing Deck

    private var nowPlayingDeck: some View {
        VStack(alignment: .leading, spacing: 10) {
            if nowPlaying.hasTrack {
                HStack(alignment: .center, spacing: 9) {
                    ZStack(alignment: .bottomTrailing) {
                        PlayerIconView(playerName: nowPlaying.app, size: 30)
                        if nowPlaying.isPlaying {
                            Circle()
                                .fill(MidtrackTheme.statusOn)
                                .overlay(Circle().strokeBorder(MidtrackTheme.surfaceHigh, lineWidth: 1.5))
                                .frame(width: 9, height: 9)
                                .offset(x: 2, y: 2)
                        }
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(nowPlaying.title)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(MidtrackTheme.onSurface)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(nowPlaying.title)

                        Text(nowPlayingSubtitle)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(nowPlayingSubtitleColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    Spacer(minLength: 4)
                }

                TimelineView(.periodic(from: .now, by: nowPlaying.isPlaying ? 0.5 : 2.0)) { context in
                    TrackTimelineView(
                        elapsed: nowPlaying.estimatedElapsed(at: context.date),
                        duration: nowPlaying.duration,
                        marker: nowPlaying.marker,
                        band: nowPlaying.band,
                        loopBand: nowPlaying.activeLoopBounds,
                        compact: true
                    ) { seconds in
                        model.scrub(to: seconds)
                    }
                }

                HStack(spacing: 6) {
                    Button {
                        model.restartTrack()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 11, weight: .semibold))
                            Text("0:00")
                                .font(.caption.weight(.semibold).monospacedDigit())
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .foregroundStyle(MidtrackTheme.onSurface)
                        .background(Capsule().fill(MidtrackTheme.card))
                        .overlay(Capsule().strokeBorder(MidtrackTheme.outlineVariant, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Restart track from 0:00 without re-jumping (⌘R)")

                    Button {
                        model.openLoopEditorForCurrentTrack()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "repeat")
                                .font(.system(size: 11, weight: .semibold))
                            Text(nowPlaying.isLoopingNow ? "Edit Loop" : "A-B")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .foregroundStyle(nowPlaying.isLoopingNow ? MidtrackTheme.onAmberContainer : MidtrackTheme.onSurface)
                        .background(
                            Capsule().fill(nowPlaying.isLoopingNow ? MidtrackTheme.amberContainer : MidtrackTheme.card)
                        )
                        .overlay(
                            Capsule().strokeBorder(
                                nowPlaying.isLoopingNow ? MidtrackTheme.amber.opacity(0.5) : MidtrackTheme.outlineVariant,
                                lineWidth: 1
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .help(nowPlaying.isLoopingNow ? "Edit active A-B loop" : "Set A-B loop for this track")

                    Spacer(minLength: 4)

                    Button {
                        model.jumpNow()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "forward.end.fill")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(nowPlaying.isLoopingNow ? "Jump to A" : "Jump Now")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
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
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "waveform")
                        .font(.title3)
                        .foregroundStyle(MidtrackTheme.primary.opacity(0.65))
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nothing Playing")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(MidtrackTheme.onSurface)
                        Text("Play a track in any app — Midtrack detects it automatically.")
                            .font(.caption2)
                            .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackInset(padding: 12, cornerRadius: 12)
    }

    private var nowPlayingSubtitle: String {
        if let activeRange = nowPlaying.activeLoopRangeLabel {
            return "Looping · \(activeRange)"
        }
        if let pausedRange = nowPlaying.pausedMatchingLoopRange {
            return "Loop rule off · \(pausedRange)"
        }
        if nowPlaying.hasCustomPlayerRule, let customLabel = nowPlaying.customRuleLabel {
            return "Custom · \(customLabel) · \(nowPlaying.app)"
        }
        var parts: [String] = []
        if !nowPlaying.artist.isEmpty { parts.append(nowPlaying.artist) }
        if !nowPlaying.app.isEmpty { parts.append(nowPlaying.app) }
        if !nowPlaying.isPlaying { parts.append("Paused") }
        return parts.joined(separator: " · ")
    }

    private var nowPlayingSubtitleColor: Color {
        if nowPlaying.isLoopingNow { return MidtrackTheme.amber }
        if nowPlaying.hasCustomPlayerRule { return MidtrackTheme.primary }
        return MidtrackTheme.onSurfaceVariant
    }

    // MARK: - Rule Footnote & Conditional Warnings

    private var ruleFootnote: some View {
        HStack(spacing: 6) {
            Text(model.panelFootnote)
                .font(.caption2)
                .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            Text(model.scopeBadgeText)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(model.scopeNeedsWarning ? MidtrackTheme.statusWarning : MidtrackTheme.primary)
        }
    }

    @ViewBuilder
    private var warningBanner: some View {
        if let error = model.errorMessage {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .foregroundStyle(MidtrackTheme.error)
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(MidtrackTheme.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if let hint = model.hintMessage {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(MidtrackTheme.statusWarning)
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Button("Open Midtrack") {
                openWindow(id: DockVisibility.mainWindowID)
                NSApp.activate(ignoringOtherApps: true)
            }
            .buttonStyle(.borderless)
            .font(.callout.weight(.medium))
            .foregroundStyle(MidtrackTheme.primary)
            .help("Open the main Midtrack window")

            Spacer()

            Button("Settings…") {
                openSettings()
                NSApp.activate(ignoringOtherApps: true)
            }
            .buttonStyle(.borderless)
            .font(.callout)
            .foregroundStyle(MidtrackTheme.onSurfaceVariant)
            .help("Open Midtrack Settings (⌘,)")

            Text("·")
                .foregroundStyle(MidtrackTheme.onSurfaceVariant.opacity(0.4))
                .accessibilityHidden(true)

            Button("Quit") {
                model.quit()
            }
            .buttonStyle(.borderless)
            .font(.callout)
            .foregroundStyle(MidtrackTheme.onSurfaceVariant)
            .help("Stop watching and quit Midtrack (⌘Q)")
        }
    }
}
