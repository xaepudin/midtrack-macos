import Foundation

/// Which media player apps Midtrack is allowed to auto-jump in.
public enum ScopeMode: String, CaseIterable, Identifiable, Sendable, Codable {
    /// Seek in every media player.
    case all
    /// Allowlist: seek only in `selectedPlayers`.
    case selected
    /// Blocklist: seek everywhere except `excludedPlayers`.
    case excluded

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All"
        case .selected: return "Only these"
        case .excluded: return "Except"
        }
    }

    public var systemImage: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .selected: return "checkmark.circle"
        case .excluded: return "slash.circle"
        }
    }
}

/// Visual appearance preference for the Midtrack Studio theme.
public enum ThemeMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// Pure player-scope filtering rules matching `song-seeker`.
public enum AppScope {
    /// Returns `true` when Auto-jump is allowed to seek tracks from `player`.
    ///
    /// In `.all` and `.excluded` modes, a session with no player name cannot be
    /// matched so it is allowed (preventing an unnamed session from silencing the app).
    /// In `.selected` (allowlist) mode, a non-empty matching player name is required.
    public static func allows(
        mode: ScopeMode,
        selected: Set<String>,
        excluded: Set<String>,
        player: String?
    ) -> Bool {
        switch mode {
        case .all:
            return true
        case .selected:
            guard let player, !player.isEmpty else { return false }
            return selected.contains(player)
        case .excluded:
            guard let player, !player.isEmpty else { return true }
            return !excluded.contains(player)
        }
    }
}
