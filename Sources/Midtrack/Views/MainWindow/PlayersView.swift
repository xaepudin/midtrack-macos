import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Manage which media players Midtrack jumps (ON = Active) vs ignores (OFF = Ignored).
struct PlayersView: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerBar

                if model.orderedPlayers.isEmpty {
                    ContentUnavailableView(
                        "No Players Seen Yet",
                        systemImage: "speaker.wave.2",
                        description: Text("Start playback in any app — YouTube Music, Spotify, Apple Music, or a browser — or add an app to ignore it ahead of time.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 280)
                    .midtrackCard(padding: 16)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(model.orderedPlayers.enumerated()), id: \.element) { index, player in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, 52)
                            }
                            PlayerRowView(model: model, player: player)
                        }
                    }
                    .midtrackCard(padding: 6)

                    footerSummary
                }
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Media Players")
                    .font(.headline)
                Text("Turn off an app to ignore its playback and keep it from resetting your active song.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button {
                pickAppToIgnore()
            } label: {
                Label("Add App…", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Choose an app to add to the list as ignored before it plays.")

            Button {
                model.refreshPlayers()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Refresh detected players")
            .accessibilityLabel("Refresh players")
        }
    }

    private var footerSummary: some View {
        HStack {
            Text("\(model.activePlayerCount) active · \(model.ignoredPlayerCount) ignored")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            if model.orderedPlayers.contains(where: { $0 != model.activePlayer && model.isPlayerActive($0) }) {
                Button("Clear Inactive History") {
                    model.clearInactivePlayers()
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.secondary)
                .help("Remove non-playing active apps from the seen history while keeping your ignored apps.")
            }
        }
        .padding(.horizontal, 4)
    }

    private func pickAppToIgnore() {
        let panel = NSOpenPanel()
        panel.title = "Choose an App to Ignore"
        panel.message = "Midtrack will leave playback from this app untouched."
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let bundle = Bundle(url: url)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        model.addPlayer(name, active: false)
    }
}
