import AppKit
import MidtrackKit
import SwiftUI
import UniformTypeIdentifiers

/// Manage 3-way App Scope (`All` · `Only these` · `Except`), search apps,
/// and customize per-app Auto-jump rules, modeled after `song-seeker`'s Apps tab.
struct PlayersView: View {
    @Bindable var model: AppModel
    @State private var searchQuery = ""

    private var filteredPlayers: [String] {
        let needle = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return model.orderedPlayers }
        return model.orderedPlayers.filter { $0.lowercased().contains(needle) }
    }

    private var clearCount: Int {
        switch model.scopeMode {
        case .selected: return model.selectedPlayers.count
        case .excluded: return model.excludedPlayers.count
        case .all: return 0
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                scopeCard
                searchAndActionsBar

                if model.orderedPlayers.isEmpty {
                    emptyStateCard
                } else if filteredPlayers.isEmpty {
                    VStack(spacing: 8) {
                        Text("No apps match “\(searchQuery)”.")
                            .font(.callout)
                            .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                        Button("Clear search") { searchQuery = "" }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                } else {
                    VStack(spacing: 8) {
                        ForEach(filteredPlayers, id: \.self) { player in
                            PlayerRowView(model: model, player: player)
                        }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 660, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    // MARK: - Scope Selector Card

    private var scopeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Jump in which apps?")
                    .font(.headline)
                    .foregroundStyle(MidtrackTheme.onSurface)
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

            HStack(alignment: .center, spacing: 10) {
                Text(model.scopeSummaryText)
                    .font(.callout)
                    .foregroundStyle(model.scopeNeedsWarning ? MidtrackTheme.statusWarning : MidtrackTheme.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 8)

                if clearCount > 0 {
                    StudioChipButton(label: "Clear (\(clearCount))", isSelected: false) {
                        model.clearScopeSelection()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackCard(padding: 16)
    }

    // MARK: - Search & Add App Bar

    private var searchAndActionsBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                    .font(.system(size: 13))
                TextField("Search apps", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.callout)
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7.5)
            .background(Capsule().fill(MidtrackTheme.surfaceHigh))
            .overlay(Capsule().strokeBorder(MidtrackTheme.outlineVariant.opacity(0.7), lineWidth: 1))

            Button {
                pickAppFromFinder()
            } label: {
                Label("Add App…", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .help("Choose a macOS application to add to the players list.")

            Button {
                model.refreshPlayers()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .help("Refresh detected players")
            .accessibilityLabel("Refresh players")
        }
    }

    private var emptyStateCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(MidtrackTheme.primary)
                .frame(width: 52, height: 52)
                .background(Circle().fill(MidtrackTheme.primaryContainer.opacity(0.6)))
            Text("No Players Detected Yet")
                .font(.headline)
                .foregroundStyle(MidtrackTheme.onSurface)
            Text("Play a track in YouTube Music, Spotify, Apple Music, or any browser — or click Add App… to pre-configure a player.")
                .font(.callout)
                .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .midtrackCard(padding: 0)
    }

    private func pickAppFromFinder() {
        let panel = NSOpenPanel()
        panel.title = "Choose an App"
        panel.message = "Add a media player app so you can configure its scope or custom jump rule."
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let bundle = Bundle(url: url)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        model.addPlayer(name)
    }
}
