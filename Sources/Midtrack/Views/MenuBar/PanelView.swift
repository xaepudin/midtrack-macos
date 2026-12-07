import AppKit
import MidtrackKit
import SwiftUI

/// Focused, compact menu bar popover (~352pt wide).
struct PanelView: View {
    @Bindable var model: AppModel
    var nowPlaying: NowPlayingState

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            nowPlayingDeck
            JumpRuleEditor(model: model, compact: true)
            ruleFootnote
            warningBanner
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 352)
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
                .opacity(model.enabled ? 1 : 0.5)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text("Midtrack")
                    .font(.headline)
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.enabled ? Color.green : Color.secondary.opacity(0.55))
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text(model.enabled ? "Watching" : "Paused")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            Toggle("Enable Midtrack", isOn: $model.enabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(model.enabled
                      ? "Pause automatic jumping. Midtrack keeps tracking songs so resuming never yanks the current track."
                      : "Resume automatic jumping on track changes.")
        }
    }

    // MARK: - Now Playing Deck

    private var nowPlayingDeck: some View {
        VStack(alignment: .leading, spacing: 10) {
            if nowPlaying.hasTrack {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nowPlaying.title)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(nowPlaying.title)

                        if !nowPlaying.artist.isEmpty {
                            Text(nowPlaying.artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer(minLength: 4)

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
                    band: nowPlaying.band,
                    compact: true
                ) { seconds in
                    model.scrub(to: seconds)
                }

                HStack(spacing: 8) {
                    Text(model.statusSummary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(model.statusSummary)

                    Spacer(minLength: 6)

                    Button {
                        model.jumpNow()
                    } label: {
                        Label("Jump Now", systemImage: "forward.end.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!nowPlaying.eligibility.isReady)
                    .help(nowPlaying.eligibility.helpText)
                }
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "waveform")
                        .font(.title3)
                        .foregroundStyle(.tertiary)
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nothing Playing")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text("Start playback in any app — Midtrack detects it automatically.")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackInset(padding: 12, cornerRadius: 10)
    }

    // MARK: - Rule Footnote & Conditional Warnings

    private var ruleFootnote: some View {
        HStack(spacing: 6) {
            Text(model.panelFootnote)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if model.ignoredPlayerCount > 0 {
                Text("\(model.ignoredPlayerCount) ignored")
                    .font(.caption2)
                    .foregroundStyle(.orange.opacity(0.85))
            }
        }
    }

    @ViewBuilder
    private var warningBanner: some View {
        if let error = model.errorMessage {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .foregroundStyle(.red)
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if let hint = model.hintMessage {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 4) {
            Button("Open Midtrack") {
                openWindow(id: DockVisibility.mainWindowID)
                NSApp.activate(ignoringOtherApps: true)
            }
            .buttonStyle(.borderless)
            .font(.callout)
            .help("Open the main Midtrack window")

            Spacer()

            Button("Settings…") {
                openSettings()
                NSApp.activate(ignoringOtherApps: true)
            }
            .buttonStyle(.borderless)
            .font(.callout)
            .foregroundStyle(.secondary)
            .help("Open Midtrack Settings (⌘,)")

            Text("·")
                .foregroundStyle(.quaternary)
                .accessibilityHidden(true)

            Button("Quit") {
                model.quit()
            }
            .buttonStyle(.borderless)
            .font(.callout)
            .foregroundStyle(.secondary)
            .help("Stop watching and quit Midtrack (⌘Q)")
        }
    }
}
