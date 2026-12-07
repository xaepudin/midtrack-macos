import Foundation

/// Structured reason why a track change was not jumped.
public enum SkipReason: Equatable, Sendable {
    case seekDisabled
    case autoNextDisabled
    case unknownLength
    case tooShort(duration: Double, minimum: Int)
    case duplicateWithinWindow
    case alreadyPastTarget(elapsed: Double, target: Double)
    case noUsableTarget

    public var userSummary: String {
        switch self {
        case .seekDisabled:
            return "Paused"
        case .autoNextDisabled:
            return "Skipped · finished naturally"
        case .unknownLength:
            return "Skipped · unknown length"
        case .tooShort(_, let minimum):
            return "Skipped · under \(SeekLogic.format(Double(minimum)))"
        case .duplicateWithinWindow:
            return "Skipped · already jumped"
        case .alreadyPastTarget(let elapsed, _):
            return "Skipped · already at \(SeekLogic.format(elapsed))"
        case .noUsableTarget:
            return "Skipped · no valid target"
        }
    }

    public var logReason: String {
        switch self {
        case .seekDisabled:
            return "seek is off"
        case .autoNextDisabled:
            return "auto-next seek is off"
        case .unknownLength:
            return "no jump: track length unknown (live stream, ad, or no duration metadata)"
        case .tooShort(let duration, let minimum):
            return "no jump: track is \(SeekLogic.format(duration)) — shorter than the "
                + "\(SeekLogic.format(Double(minimum))) minimum"
        case .duplicateWithinWindow:
            return "(dedup — already seeked)"
        case .alreadyPastTarget(let elapsed, let target):
            return "skip (already at \(Int(elapsed))s > target \(Int(target))s)"
        case .noUsableTarget:
            return "no jump: the rule has no usable target"
        }
    }
}

/// Pre-click readiness of the "Jump Now" action for the current snapshot.
public enum JumpEligibility: Equatable, Sendable {
    case ready
    case paused
    case noMedia
    case ignoredPlayer(String)
    case unknownDuration

    public var isReady: Bool { self == .ready }

    public var helpText: String {
        switch self {
        case .ready:
            return "Jump the current track to the configured target"
        case .paused:
            return "Resume Midtrack first — jumping is paused"
        case .noMedia:
            return "Nothing is playing"
        case .ignoredPlayer(let player):
            return "\(player) is ignored — enable it in Players to jump its tracks"
        case .unknownDuration:
            return "Cannot jump a live stream or track with unknown length"
        }
    }
}

/// Structured decision emitted by `Watcher` for UI display, Activity history, and logs.
public enum WatcherEvent: Equatable, Sendable {
    case baseline(title: String, artist: String?, app: String?)
    case jumped(title: String,
                artist: String?,
                app: String?,
                target: Double,
                duration: Double,
                previousElapsed: Double,
                manual: Bool)
    case skipped(title: String, artist: String?, app: String?, reason: SkipReason)
    case ignoredPlayer(app: String?)
    case waitingForDuration(title: String, app: String?)
    case absorbedRepost(title: String)
    case mediaGapKeepingBaseline
    case baselineReset

    /// Short, plain-English status line for user-facing surfaces.
    public var userSummary: String {
        switch self {
        case .baseline:
            return "Baseline · next track jumps"
        case .jumped(_, _, _, let target, _, _, let manual):
            return manual ? "Jumped to \(SeekLogic.format(target)) (manual)" : "Jumped to \(SeekLogic.format(target))"
        case .skipped(_, _, _, let reason):
            return reason.userSummary
        case .ignoredPlayer(let app):
            let name = (app?.isEmpty == false) ? app! : "This player"
            return "\(name) is ignored"
        case .waitingForDuration:
            return "Waiting for track length…"
        case .absorbedRepost:
            return "Baseline · next track jumps"
        case .mediaGapKeepingBaseline:
            return "Waiting for next track…"
        case .baselineReset:
            return "Idle · waiting for playback"
        }
    }

    /// Detailed line written to `AppLog` and diagnostics.
    public var logMessage: String {
        switch self {
        case .baseline(let title, _, let app):
            return "Watching \(app ?? "") · \(title) (baseline)"
        case .jumped(let title, _, let app, let target, let duration, let previousElapsed, let manual):
            if manual {
                return "SEEK (manual) \(title) → \(SeekLogic.format(target)) "
                    + "(dur \(Int(duration))s, was \(Int(previousElapsed))s)"
            }
            return "SEEK \(title) → \(SeekLogic.format(target)) "
                + "(dur \(Int(duration))s, was \(Int(previousElapsed))s) [\(app ?? "")]"
        case .skipped(let title, _, _, let reason):
            switch reason {
            case .duplicateWithinWindow:
                return "Track change: \(title) \(reason.logReason)"
            default:
                return "Track change: \(title) — \(reason.logReason)"
            }
        case .ignoredPlayer(let app):
            return "Ignoring \(app ?? "a session with no player name") — on the ignore list"
        case .waitingForDuration(let title, _):
            return "Track change: \(title) (waiting for duration)"
        case .absorbedRepost(let title):
            return "Same track re-posted right after the baseline — absorbing (\(title))"
        case .mediaGapKeepingBaseline:
            return "No media… (keeping baseline)"
        case .baselineReset:
            return "No media playing (baseline reset)"
        }
    }
}

/// One row in the in-app Recent Activity feed.
public struct ActivityEntry: Identifiable, Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case jumped
        case skipped
        case baseline
        case ignored
    }

    public let id: UUID
    public let date: Date
    public let kind: Kind
    public let title: String
    public let artist: String?
    public let player: String?
    public let detail: String

    public init(id: UUID = UUID(),
                date: Date = Date(),
                kind: Kind,
                title: String,
                artist: String? = nil,
                player: String? = nil,
                detail: String) {
        self.id = id
        self.date = date
        self.kind = kind
        self.title = title
        self.artist = artist
        self.player = player
        self.detail = detail
    }

    /// Converts notable watcher events into user-facing activity entries.
    /// Low-level housekeeping events (repost absorption, transient gaps) return `nil`.
    public static func from(_ event: WatcherEvent, at date: Date = Date()) -> ActivityEntry? {
        switch event {
        case .jumped(let title, let artist, let app, let target, _, _, let manual):
            return ActivityEntry(
                date: date,
                kind: .jumped,
                title: title,
                artist: artist,
                player: app,
                detail: manual ? "Jumped to \(SeekLogic.format(target)) (manual)" : "Jumped to \(SeekLogic.format(target))"
            )
        case .skipped(let title, let artist, let app, let reason):
            return ActivityEntry(
                date: date,
                kind: .skipped,
                title: title,
                artist: artist,
                player: app,
                detail: reason.userSummary
            )
        case .baseline(let title, let artist, let app):
            return ActivityEntry(
                date: date,
                kind: .baseline,
                title: title,
                artist: artist,
                player: app,
                detail: "Baseline · next track jumps"
            )
        case .ignoredPlayer(let app):
            let name = (app?.isEmpty == false) ? app! : "Unknown player"
            return ActivityEntry(
                date: date,
                kind: .ignored,
                title: name,
                artist: nil,
                player: name,
                detail: "Ignored player"
            )
        case .waitingForDuration, .absorbedRepost, .mediaGapKeepingBaseline, .baselineReset:
            return nil
        }
    }
}
