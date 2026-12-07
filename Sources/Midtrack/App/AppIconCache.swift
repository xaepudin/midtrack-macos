import AppKit
import Foundation

/// Resolves and caches macOS application icons for players seen in Now Playing.
@MainActor
final class AppIconCache {
    static let shared = AppIconCache()

    private var cache: [String: NSImage] = [:]
    private var missing: Set<String> = []

    func icon(for playerName: String) -> NSImage? {
        guard !playerName.isEmpty else { return nil }
        if let cached = cache[playerName] { return cached }
        if missing.contains(playerName) { return nil }

        if let resolved = lookupIcon(for: playerName) {
            resolved.size = NSSize(width: 32, height: 32)
            cache[playerName] = resolved
            return resolved
        }

        missing.insert(playerName)
        return nil
    }

    /// Clears negative lookups so newly launched apps can resolve their icon.
    func clearMissing() {
        missing.removeAll()
    }

    private func lookupIcon(for playerName: String) -> NSImage? {
        let lower = playerName.lowercased()

        // 1. Running applications (exact or case-insensitive localized name match).
        if let running = NSWorkspace.shared.runningApplications.first(where: {
            $0.localizedName?.lowercased() == lower
        }), let icon = running.icon {
            return icon
        }

        // 2. Installed bundles in standard Applications folders.
        let searchRoots = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
        ]
        for root in searchRoots {
            let candidate = root.appendingPathComponent("\(playerName).app")
            if FileManager.default.fileExists(atPath: candidate.path) {
                return NSWorkspace.shared.icon(forFile: candidate.path)
            }
        }

        // 3. Common macOS Now Playing display name aliases (e.g. "Apple Music" -> Music.app).
        let aliases: [String: String] = [
            "apple music": "/System/Applications/Music.app",
            "music": "/System/Applications/Music.app",
            "tv": "/System/Applications/TV.app",
            "podcasts": "/System/Applications/Podcasts.app",
            "safari": "/System/Applications/Safari.app",
            "google chrome": "/Applications/Google Chrome.app",
            "chrome": "/Applications/Google Chrome.app",
            "spotify": "/Applications/Spotify.app",
            "firefox": "/Applications/Firefox.app",
            "arc": "/Applications/Arc.app",
            "brave browser": "/Applications/Brave Browser.app",
            "iina": "/Applications/IINA.app",
            "vlc": "/Applications/VLC.app",
        ]
        if let path = aliases[lower], FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }

        return nil
    }
}
