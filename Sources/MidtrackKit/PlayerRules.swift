import Foundation

/// Per-player custom Auto-jump rule overriding the global mode, target, and auto-next setting.
/// Guardrails (`guardrailsEnabled`, `minDurationSeconds`, `maxTargetPercent`) always inherit
/// from the global settings, matching `song-seeker`.
public struct PlayerRule: Equatable, Sendable, Codable {
    public var mode: Prefs.Mode
    public var absoluteSeconds: Int
    public var relativePercent: Int
    public var randomMin: Int
    public var randomMax: Int
    public var seekOnAutoNext: Bool

    public init(
        mode: Prefs.Mode,
        absoluteSeconds: Int,
        relativePercent: Int,
        randomMin: Int,
        randomMax: Int,
        seekOnAutoNext: Bool
    ) {
        self.mode = mode
        self.absoluteSeconds = clamp(absoluteSeconds, 1...7200)
        self.relativePercent = clamp(relativePercent, 1...99)
        self.randomMin = clamp(randomMin, 1...99)
        self.randomMax = clamp(randomMax, 1...99)
        self.seekOnAutoNext = seekOnAutoNext
    }

    public init(from settings: SeekSettings) {
        self.init(
            mode: settings.mode,
            absoluteSeconds: settings.absoluteSeconds,
            relativePercent: settings.relativePercent,
            randomMin: settings.randomMin,
            randomMax: settings.randomMax,
            seekOnAutoNext: settings.seekOnAutoNext
        )
    }

    public var window: ClosedRange<Int> {
        let low = clamp(min(randomMin, randomMax), 1...99)
        return low...clamp(max(randomMin, randomMax), low...99)
    }
}

/// Resolves the effective `SeekSettings` for a player by overlaying an optional `PlayerRule`
/// onto the global rule.
public enum PlayerRules {
    public static func effective(global: SeekSettings, override: PlayerRule?) -> SeekSettings {
        guard let override else { return global }
        return SeekSettings(
            mode: override.mode,
            absoluteSeconds: clamp(override.absoluteSeconds, 1...7200),
            relativePercent: clamp(override.relativePercent, 1...99),
            randomMin: clamp(override.randomMin, 1...99),
            randomMax: clamp(override.randomMax, 1...99),
            seekOnAutoNext: override.seekOnAutoNext,
            guardrailsEnabled: global.guardrailsEnabled,
            minDurationSeconds: global.minDurationSeconds,
            maxTargetPercent: global.maxTargetPercent
        )
    }
}
