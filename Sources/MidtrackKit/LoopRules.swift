import Foundation

/// How an A-B loop rule matches a track's title.
public enum TitleMatchMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case contains
    case exact

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .contains: return "Contains"
        case .exact: return "Exact"
        }
    }

    public var hint: String {
        switch self {
        case .contains: return "Matches any title containing this text (ignores case)."
        case .exact: return "Matches only when the full title is identical (ignores case)."
        }
    }
}

/// Per-app, per-track A-B loop rule.
///
/// When `player` is playing a track matching `titleQuery` (using `matchMode`),
/// Midtrack loops playback between `startSeconds` (A) and `endSeconds` (B).
public struct LoopRule: Identifiable, Equatable, Sendable, Codable {
    public var id: String
    public var player: String
    public var titleQuery: String
    public var matchMode: TitleMatchMode
    public var startSeconds: Double
    public var endSeconds: Double
    public var enabled: Bool
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        player: String,
        titleQuery: String,
        matchMode: TitleMatchMode = .contains,
        startSeconds: Double,
        endSeconds: Double,
        enabled: Bool = true,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.player = player
        self.titleQuery = titleQuery
        self.matchMode = matchMode
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.enabled = enabled
        self.createdAt = createdAt
    }

    /// Compact range label, e.g. `"0:45–1:20"`.
    public var rangeLabel: String {
        "\(LoopRules.formatTimestamp(startSeconds))–\(LoopRules.formatTimestamp(endSeconds))"
    }
}

/// Pure A-B loop matching, bounds validation, loop timing, and timestamp formatting/parsing.
/// Zero UI dependencies so the entire decision layer is unit-tested directly.
public enum LoopRules {
    /// Minimum allowed distance between A and B so players never thrash.
    public static let minSpanSeconds: TimeInterval = 1.0

    /// Safety margin before the true track end so players don't auto-advance before loop-back.
    public static let trackEndMarginSeconds: TimeInterval = 0.5

    /// Lead time before B when we issue `seek(to: A)` to compensate for player latency.
    public static let loopLeadMarginSeconds: TimeInterval = 0.15

    /// Minimum cooldown between consecutive loop-back seeks while MediaRemote settles.
    public static let loopSeekCooldownSeconds: TimeInterval = 1.2

    private static let minCheckDelaySeconds: TimeInterval = 0.10
    private static let nearBoundaryWindowSeconds: TimeInterval = 1.50
    private static let maxCheckDelaySeconds: TimeInterval = 5.00

    public static func isValid(_ rule: LoopRule) -> Bool {
        !rule.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !rule.player.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !rule.titleQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && rule.startSeconds.isFinite
            && rule.endSeconds.isFinite
            && rule.startSeconds >= 0
            && rule.endSeconds >= rule.startSeconds + minSpanSeconds
    }

    /// True when `rule` is enabled and matches both `player` and `trackTitle`.
    public static func matches(_ rule: LoopRule, player: String?, trackTitle: String?) -> Bool {
        guard rule.enabled, isValid(rule) else { return false }
        guard let player, let trackTitle else { return false }
        let trimmedPlayer = player.trimmingCharacters(in: .whitespacesAndNewlines)
        let rulePlayer = rule.player.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPlayer.isEmpty, trimmedPlayer.caseInsensitiveCompare(rulePlayer) == .orderedSame else {
            return false
        }
        let query = rule.titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trackTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !title.isEmpty else { return false }

        switch rule.matchMode {
        case .contains:
            return title.localizedCaseInsensitiveContains(query)
        case .exact:
            return title.localizedCaseInsensitiveCompare(query) == .orderedSame
        }
    }

    /// Finds the best enabled matching rule for `(player, trackTitle)`.
    /// Prefers `.exact` over `.contains`, and longer (more specific) title queries over shorter ones.
    public static func findMatchingRule(
        _ rules: [LoopRule],
        player: String?,
        trackTitle: String?,
        includeDisabled: Bool = false
    ) -> LoopRule? {
        var best: LoopRule?
        for rule in rules {
            let probe = includeDisabled ? LoopRule(
                id: rule.id,
                player: rule.player,
                titleQuery: rule.titleQuery,
                matchMode: rule.matchMode,
                startSeconds: rule.startSeconds,
                endSeconds: rule.endSeconds,
                enabled: true,
                createdAt: rule.createdAt
            ) : rule
            guard matches(probe, player: player, trackTitle: trackTitle) else { continue }
            if let currentBest = best {
                if isMoreSpecific(rule, than: currentBest) {
                    best = rule
                }
            } else {
                best = rule
            }
        }
        return best
    }

    private static func isMoreSpecific(_ candidate: LoopRule, than current: LoopRule) -> Bool {
        if candidate.matchMode != current.matchMode {
            return candidate.matchMode == .exact
        }
        let candidateLen = candidate.titleQuery.trimmingCharacters(in: .whitespacesAndNewlines).count
        let currentLen = current.titleQuery.trimmingCharacters(in: .whitespacesAndNewlines).count
        return candidateLen > currentLen
    }

    /// Computes effective `(start, end)` clamped safely inside `duration`.
    /// Returns `nil` if the rule is invalid or `start` lies past the usable track end.
    public static func effectiveBounds(
        for rule: LoopRule,
        duration: Double
    ) -> (start: Double, end: Double)? {
        guard isValid(rule) else { return nil }
        guard duration > 0 else { return (rule.startSeconds, rule.endSeconds) }
        let maxEnd = duration - trackEndMarginSeconds
        guard rule.startSeconds <= maxEnd - minSpanSeconds else { return nil }
        let clampedEnd = min(rule.endSeconds, maxEnd)
        guard clampedEnd >= rule.startSeconds + minSpanSeconds else { return nil }
        return (rule.startSeconds, clampedEnd)
    }

    /// True when playback has reached or passed B (within `leadMargin`).
    public static func shouldLoopBack(
        position: Double,
        start: Double,
        end: Double,
        leadMargin: TimeInterval = loopLeadMarginSeconds
    ) -> Bool {
        end > start && position >= end - leadMargin
    }

    /// Computes the adaptive delay until the next loop boundary check while playing.
    /// Sleeps up to 5 s when far from B, tightening down to 0.1 s as playback approaches B.
    public static func nextCheckDelay(
        position: Double,
        end: Double,
        rate: Double
    ) -> TimeInterval {
        let remainingTrack = end - position
        guard remainingTrack > 0 else { return minCheckDelaySeconds }
        let speed = (rate > 0 && rate.isFinite) ? rate : 1.0
        let remainingWall = remainingTrack / speed
        if remainingWall <= nearBoundaryWindowSeconds {
            return clamp(remainingWall - loopLeadMarginSeconds, minCheckDelaySeconds...0.25)
        }
        return clamp(remainingWall - 1.0, 0.25...maxCheckDelaySeconds)
    }

    /// Parses a user-entered timestamp into seconds:
    /// - `"90"` -> `90`
    /// - `"1:30"` -> `90`
    /// - `"1:02:03"` -> `3723`
    /// Returns `nil` for blank, negative, or malformed inputs.
    public static func parseTimestamp(_ raw: String) -> Double? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        switch parts.count {
        case 1:
            guard let secs = Int(parts[0]), secs >= 0 else { return nil }
            return Double(secs)
        case 2:
            guard let mins = Int(parts[0]), let secs = Int(parts[1]),
                  mins >= 0, (0...59).contains(secs) else { return nil }
            return Double(mins * 60 + secs)
        case 3:
            guard let hrs = Int(parts[0]), let mins = Int(parts[1]), let secs = Int(parts[2]),
                  hrs >= 0, (0...59).contains(mins), (0...59).contains(secs) else { return nil }
            return Double(hrs * 3600 + mins * 60 + secs)
        default:
            return nil
        }
    }

    /// Formats seconds as `m:ss` (or `h:mm:ss` for >= 1 hour).
    public static func formatTimestamp(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return "\(hrs):\(String(format: "%02d", mins)):\(String(format: "%02d", secs))"
        }
        return "\(mins):\(String(format: "%02d", secs))"
    }
}
