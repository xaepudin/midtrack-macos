import Foundation

/// The values that decide where a track is jumped to.
public struct SeekSettings: Equatable, Sendable {
    public var mode: Prefs.Mode
    public var absoluteSeconds: Int
    public var relativePercent: Int
    public var randomMin: Int
    public var randomMax: Int
    public var seekOnAutoNext: Bool
    /// Whether the two limits below are applied. Off by default.
    public var guardrailsEnabled: Bool
    /// Skip tracks shorter than this many seconds. 0 turns the limit off.
    public var minDurationSeconds: Int
    /// Never jump past this percent of the track. 0 turns the limit off.
    public var maxTargetPercent: Int

    public init(mode: Prefs.Mode,
                absoluteSeconds: Int,
                relativePercent: Int,
                randomMin: Int,
                randomMax: Int,
                seekOnAutoNext: Bool = true,
                guardrailsEnabled: Bool = false,
                minDurationSeconds: Int = 0,
                maxTargetPercent: Int = 0) {
        self.mode = mode
        self.absoluteSeconds = absoluteSeconds
        self.relativePercent = relativePercent
        self.randomMin = randomMin
        self.randomMax = randomMax
        self.seekOnAutoNext = seekOnAutoNext
        self.guardrailsEnabled = guardrailsEnabled
        self.minDurationSeconds = minDurationSeconds
        self.maxTargetPercent = maxTargetPercent
    }

    /// The global default rule, as persisted in UserDefaults.
    public static var current: SeekSettings { Prefs.settings }

    /// The random window as a percentage range, always ordered and in bounds.
    public var window: ClosedRange<Int> {
        let low = clamp(min(randomMin, randomMax), 1...99)
        return low...clamp(max(randomMin, randomMax), low...99)
    }

    /// " · >1:30, ≤80%" — the guardrails in force, " · guardrails off" when the
    /// toggle is off, or "" when the toggle is on but both limits are 0.
    public var guardrailSummary: String {
        guard guardrailsEnabled else { return " · guardrails off" }
        var parts: [String] = []
        if minDurationSeconds > 0 { parts.append(">\(SeekLogic.format(Double(minDurationSeconds)))") }
        if (1...99).contains(maxTargetPercent) { parts.append("≤\(maxTargetPercent)%") }
        return parts.isEmpty ? "" : " · " + parts.joined(separator: ", ")
    }
}

/// Curated one-click presets for each jump mode.
public enum SeekPresets {
    public struct TimePreset: Identifiable, Equatable, Sendable {
        public let seconds: Int
        public var id: Int { seconds }
        public var label: String { SeekLogic.format(Double(seconds)) }
        public init(seconds: Int) { self.seconds = seconds }
    }

    public struct PercentPreset: Identifiable, Equatable, Sendable {
        public let percent: Int
        public var id: Int { percent }
        public var label: String { "\(percent)%" }
        public init(percent: Int) { self.percent = percent }
    }

    public struct RandomPreset: Identifiable, Equatable, Sendable {
        public let minPercent: Int
        public let maxPercent: Int
        public var id: String { "\(minPercent)-\(maxPercent)" }
        public var label: String { "\(minPercent)–\(maxPercent)%" }
        public init(minPercent: Int, maxPercent: Int) {
            self.minPercent = minPercent
            self.maxPercent = maxPercent
        }
    }

    public static let time: [TimePreset] = [
        TimePreset(seconds: 15),
        TimePreset(seconds: 30),
        TimePreset(seconds: 45),
        TimePreset(seconds: 60),
        TimePreset(seconds: 90),
    ]

    public static let percent: [PercentPreset] = [
        PercentPreset(percent: 15),
        PercentPreset(percent: 25),
        PercentPreset(percent: 35),
        PercentPreset(percent: 50),
    ]

    public static let random: [RandomPreset] = [
        RandomPreset(minPercent: 10, maxPercent: 30),
        RandomPreset(minPercent: 15, maxPercent: 50),
        RandomPreset(minPercent: 20, maxPercent: 60),
        RandomPreset(minPercent: 30, maxPercent: 70),
    ]
}

/// Where to jump. Kept free of any media plumbing so it can be tested directly.
public enum SeekLogic {
    /// A track needs a usable length before anything can be aimed at.
    public static func hasLength(_ duration: Double) -> Bool { duration > 1 }

    /// In fixed Time mode without duration-dependent guardrails (min length or
    /// max jump ceiling), the target offset is already known even before the
    /// player publishes track duration metadata.
    public static func canSeekWithoutDuration(_ settings: SeekSettings) -> Bool {
        guard settings.mode == .absolute else { return false }
        guard settings.guardrailsEnabled else { return true }
        return settings.minDurationSeconds == 0 && !(1...99).contains(settings.maxTargetPercent)
    }

    /// Why this track gets no jump at all, or `nil` when it is a candidate.
    public static func skipReason(duration: Double, settings: SeekSettings) -> String? {
        if !hasLength(duration) {
            if canSeekWithoutDuration(settings) { return nil }
            return "track length unknown (live stream, ad, or no duration metadata)"
        }
        if settings.guardrailsEnabled,
           settings.minDurationSeconds > 0,
           duration < Double(settings.minDurationSeconds) {
            return "track is \(format(duration)) — shorter than the "
                + "\(format(Double(settings.minDurationSeconds))) minimum"
        }
        return nil
    }

    /// The target offset for a track of `duration` seconds, or `nil` when the
    /// guardrails rule the track out.
    public static func computeTarget(duration: Double,
                                     settings: SeekSettings = .current,
                                     randomPercent: Int? = nil) -> Double? {
        guard skipReason(duration: duration, settings: settings) == nil else { return nil }
        let target: Double
        switch settings.mode {
        case .absolute:
            target = Double(clamp(settings.absoluteSeconds, 1...7200))
        case .relative:
            target = duration * Double(clamp(settings.relativePercent, 1...99)) / 100
        case .random:
            let window = settings.window
            let pick = randomPercent.map { clamp($0, window) } ?? Int.random(in: window)
            target = duration * Double(pick) / 100
        }
        guard target.isFinite, target > 0 else { return nil }
        if !hasLength(duration) {
            return max(target, 0.5)
        }
        var ceiling = duration - 2
        if settings.guardrailsEnabled, (1...99).contains(settings.maxTargetPercent) {
            ceiling = min(ceiling, duration * Double(settings.maxTargetPercent) / 100)
        }
        return min(max(target, 0.5), max(ceiling, 1))
    }

    /// Extrapolates the live playback position at `now` from a MediaRemote snapshot's
    /// `(elapsed, rate, timestamp)`. When playing (`rate > 0`) and `timestamp > 0`,
    /// advances by `(now - timestamp) * rate` and clamps to `[0, duration]` when known.
    public static func estimateElapsed(
        elapsed: Double,
        rate: Double,
        timestamp: Double,
        now: Date = Date(),
        duration: Double = -1
    ) -> Double {
        let base = max(0, elapsed.isFinite ? elapsed : 0)
        var estimated = base
        if rate > 0, rate.isFinite, timestamp > 0, timestamp.isFinite {
            let delta = max(0, now.timeIntervalSince1970 - timestamp)
            estimated = base + delta * rate
        }
        if duration > 0, duration.isFinite {
            return min(estimated, duration)
        }
        return estimated
    }

    /// `m:ss`, e.g. `1:05`.
    public static func format(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }

    /// Compact label for badges and per-app rows: `"1:00"`, `"20%"`, or `"15–60%"`.
    public static func compactModeLabel(_ settings: SeekSettings) -> String {
        switch settings.mode {
        case .absolute: return format(Double(clamp(settings.absoluteSeconds, 1...7200)))
        case .relative: return "\(clamp(settings.relativePercent, 1...99))%"
        case .random:
            let window = settings.window
            return "\(window.lowerBound)–\(window.upperBound)%"
        }
    }

    /// "20%" / "1:30" / "random 15–60%" — one short label for compact surfaces.
    public static func modeLabel(_ settings: SeekSettings) -> String {
        switch settings.mode {
        case .absolute: return format(Double(clamp(settings.absoluteSeconds, 1...7200)))
        case .relative: return "\(clamp(settings.relativePercent, 1...99))%"
        case .random:
            let window = settings.window
            return "random \(window.lowerBound)–\(window.upperBound)%"
        }
    }

    /// One-line summary of the active rule.
    public static func describe(_ settings: SeekSettings) -> String {
        switch settings.mode {
        case .absolute:
            return "Time · jump to \(format(Double(clamp(settings.absoluteSeconds, 1...7200))))"
        case .relative:
            return "Percent · jump to \(clamp(settings.relativePercent, 1...99))% of the track"
        case .random:
            let window = settings.window
            return "Random · jump somewhere between \(window.lowerBound)% and \(window.upperBound)%"
        }
    }
}

/// Shared bounds helper.
func clamp<T: Comparable>(_ value: T, _ range: ClosedRange<T>) -> T {
    min(max(value, range.lowerBound), range.upperBound)
}
