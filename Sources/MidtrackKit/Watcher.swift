import Foundation

/// Decides when a track change deserves a seek.
///
/// The rules baseline whatever is playing at launch, wait for a length before
/// jumping, never seek the same track twice inside the dedup window, honour the
/// guardrails and player deny-list, and only trust a position that clearly
/// belongs to the new track.
public final class Watcher {
    public typealias Snapshot = JXAReader.Snapshot

    /// Called after a successful jump (automatic or manual).
    public var onSeek: ((String, Double) -> Void)?
    /// Structured event emitted on every decision for UI, Activity history, and logs.
    public var onEvent: ((WatcherEvent) -> Void)?
    /// Human-readable log line for every decision.
    public var onState: ((String) -> Void)?

    /// Injected so tests can observe decisions without touching the real
    /// private API, the clock, or user preferences.
    public var seek: (Double) -> Bool = { MediaRemote.seek(to: $0) }
    public var settings: () -> SeekSettings = { .current }
    public var isEnabled: () -> Bool = { Prefs.enabled }
    public var ignoresPlayer: (String?) -> Bool = { Prefs.ignoresPlayer($0) }
    public var now: () -> Date = Date.init
    public var recordJump: (String, Double) -> Void = { title, target in
        Prefs.lastJumpTitle = title
        Prefs.lastJumpAt = target
    }

    /// Wall-clock silence duration before the baseline is dropped. Decoupled from
    /// polling frequency so adaptive reader throttling never changes behavior.
    public var noMediaResetInterval: TimeInterval = 4.5
    /// How far past the target a trusted position may be before a manual skip is
    /// left alone instead of being yanked backwards.
    public var pastMargin: TimeInterval = 5
    /// The same track is not jumped twice inside this window.
    public var dedupWindow: TimeInterval = 30
    /// A metadata re-post carrying the same title this soon after the baseline is
    /// the same track, not a new one.
    public var baselineAbsorbWindow: TimeInterval = 3

    private var lastKey: String?
    private var lastElapsed = 0.0
    private var lastDuration = 0.0
    private var pendingKey: String?
    private var pendingAutoNext = false
    private var pendingPreviousPosition = 0.0
    private var noMediaSince: Date?
    private var ignoredPlayer: String?
    private var lastSeekKey: String?
    private var lastSeekTitle: String?
    private var lastSeekHadEmptyArtist = false
    private var lastSeekAt = Date.distantPast
    private var baselineTitle: String?
    private var baselineAt = Date.distantPast

    public init() {}

    public func tick(_ snapshot: Snapshot?) {
        let currentTime = now()

        guard let snapshot, let key = snapshot.identity else {
            // Players (Chrome especially) briefly drop their now-playing session
            // during track transitions. Keep the baseline across brief gaps and
            // only reset once silence exceeds `noMediaResetInterval`.
            if noMediaSince == nil {
                noMediaSince = currentTime
                if lastKey != nil {
                    emit(.mediaGapKeepingBaseline)
                }
            }
            if let silenceStart = noMediaSince,
               currentTime.timeIntervalSince(silenceStart) >= noMediaResetInterval {
                if lastKey != nil {
                    emit(.baselineReset)
                }
                lastKey = nil
                pendingKey = nil
                baselineTitle = nil
            }
            return
        }

        noMediaSince = nil

        // On the deny-list: ignore the session outright without touching the
        // baseline so a browser video never makes the real song look new again.
        guard !ignoresPlayer(snapshot.app) else {
            if ignoredPlayer != snapshot.app {
                ignoredPlayer = snapshot.app
                emit(.ignoredPlayer(app: snapshot.app))
            }
            return
        }
        ignoredPlayer = nil

        // A track that appeared before its length was known: judge it as soon as
        // the length shows up.
        if let pendingKey, pendingKey == key, SeekLogic.hasLength(snapshot.duration) {
            self.pendingKey = nil
            doSeek(snapshot, autoNext: pendingAutoNext, previousPosition: pendingPreviousPosition)
            return
        }

        guard let previous = lastKey else {
            // Baseline — never jump the track that was already playing at launch.
            lastKey = key
            lastElapsed = snapshot.elapsed
            lastDuration = snapshot.duration
            baselineTitle = snapshot.title
            baselineAt = currentTime
            emit(.baseline(title: snapshot.title ?? "", artist: snapshot.artist, app: snapshot.app))
            return
        }

        if key == previous {
            lastElapsed = snapshot.elapsed
            if snapshot.duration > 0 { lastDuration = snapshot.duration }
            return
        }

        // Absorb a re-post of the baseline track right after launch when fuller
        // metadata (artist or corrected duration) arrives a moment later.
        if snapshot.title == baselineTitle, currentTime.timeIntervalSince(baselineAt) < baselineAbsorbWindow {
            lastKey = key
            lastElapsed = snapshot.elapsed
            lastDuration = snapshot.duration
            emit(.absorbedRepost(title: snapshot.title ?? ""))
            return
        }

        // Track change. A track that ended on its own is judged differently from
        // one the user skipped away from.
        let autoNext = lastDuration > 0 && lastElapsed >= lastDuration - 3.0
        let previousPosition = lastElapsed
        let rule = settings()
        if !SeekLogic.hasLength(snapshot.duration) && !SeekLogic.canSeekWithoutDuration(rule) {
            pendingKey = key
            pendingAutoNext = autoNext
            pendingPreviousPosition = previousPosition
            lastKey = key
            lastElapsed = snapshot.elapsed
            emit(.waitingForDuration(title: snapshot.title ?? "?", app: snapshot.app))
            return
        }
        lastKey = key
        doSeek(snapshot, autoNext: autoNext, previousPosition: previousPosition)
    }

    /// Evaluates whether "Jump now" can run on `snapshot`, so the UI can reflect
    /// availability and show an accurate explanation before the user clicks.
    public func jumpEligibility(for snapshot: Snapshot?) -> JumpEligibility {
        guard isEnabled() else { return .paused }
        guard let snapshot, snapshot.identity != nil else { return .noMedia }
        if ignoresPlayer(snapshot.app) {
            return .ignoredPlayer(snapshot.app ?? "That player")
        }
        var rule = settings()
        rule.minDurationSeconds = 0
        guard SeekLogic.hasLength(snapshot.duration) || SeekLogic.canSeekWithoutDuration(rule) else {
            return .unknownDuration
        }
        return .ready
    }

    /// Applies the rule to the song already playing. Bypasses dedup and min-length
    /// guardrail, but still respects pause state, player ignore list, unknown length
    /// (unless in Time mode without max-jump ceiling), and max-jump ceiling.
    @discardableResult
    public func jumpNow(_ snapshot: Snapshot?) -> String {
        guard let snapshot, let key = snapshot.identity, let title = snapshot.title else {
            return "Nothing is playing."
        }
        guard isEnabled() else { return "Seek is off." }
        guard !ignoresPlayer(snapshot.app) else {
            return "\(snapshot.app ?? "That player") is on the ignore list."
        }
        var rule = settings()
        rule.minDurationSeconds = 0
        guard SeekLogic.hasLength(snapshot.duration) || SeekLogic.canSeekWithoutDuration(rule) else {
            return "No jump: track length unknown (live stream, ad, or no duration metadata)"
        }
        guard let target = SeekLogic.computeTarget(duration: snapshot.duration, settings: rule) else {
            return "No jump: the rule has no usable target."
        }

        _ = seek(target)
        lastSeekKey = key
        lastSeekTitle = title
        lastSeekHadEmptyArtist = (snapshot.artist ?? "").isEmpty
        lastSeekAt = now()
        recordJump(title, target)
        onSeek?(title, target)
        let event = WatcherEvent.jumped(
            title: title,
            artist: snapshot.artist,
            app: snapshot.app,
            target: target,
            duration: snapshot.duration,
            previousElapsed: snapshot.elapsed,
            manual: true
        )
        emit(event)
        return event.logMessage
    }

    /// Direct interactive scrub on the timeline to an explicit position in seconds.
    @discardableResult
    public func seekManual(to seconds: Double, snapshot: Snapshot?) -> Bool {
        guard let snapshot, SeekLogic.hasLength(snapshot.duration) else { return false }
        let clamped = min(max(seconds, 0), max(0, snapshot.duration - 1))
        return seek(clamped)
    }

    private func doSeek(_ snapshot: Snapshot, autoNext: Bool, previousPosition: Double) {
        guard let key = snapshot.identity else { return }
        let title = snapshot.title ?? "?"

        // Master switch off: keep tracking the baseline so re-enabling mid-song
        // does not yank the current track.
        guard isEnabled() else {
            remember(snapshot)
            emit(.skipped(title: title, artist: snapshot.artist, app: snapshot.app, reason: .seekDisabled))
            return
        }

        let rule = settings()

        if autoNext, !rule.seekOnAutoNext {
            remember(snapshot)
            emit(.skipped(title: title, artist: snapshot.artist, app: snapshot.app, reason: .autoNextDisabled))
            return
        }

        if !SeekLogic.hasLength(snapshot.duration) && !SeekLogic.canSeekWithoutDuration(rule) {
            remember(snapshot)
            emit(.skipped(title: title, artist: snapshot.artist, app: snapshot.app, reason: .unknownLength))
            return
        }

        if SeekLogic.hasLength(snapshot.duration),
           rule.guardrailsEnabled,
           rule.minDurationSeconds > 0,
           snapshot.duration < Double(rule.minDurationSeconds) {
            remember(snapshot)
            emit(.skipped(
                title: title,
                artist: snapshot.artist,
                app: snapshot.app,
                reason: .tooShort(duration: snapshot.duration, minimum: rule.minDurationSeconds)
            ))
            return
        }

        let isSameTrackRepost = lastSeekHadEmptyArtist
            && snapshot.title == lastSeekTitle
            && !(snapshot.artist ?? "").isEmpty
        if (key == lastSeekKey || isSameTrackRepost), now().timeIntervalSince(lastSeekAt) < dedupWindow {
            lastSeekKey = key
            if isSameTrackRepost { lastSeekHadEmptyArtist = false }
            remember(snapshot)
            emit(.skipped(title: title, artist: snapshot.artist, app: snapshot.app, reason: .duplicateWithinWindow))
            return
        }

        guard let target = SeekLogic.computeTarget(duration: snapshot.duration, settings: rule) else {
            remember(snapshot)
            emit(.skipped(title: title, artist: snapshot.artist, app: snapshot.app, reason: .noUsableTarget))
            return
        }

        if !autoNext, positionBelongsToNewTrack(snapshot, previousPosition: previousPosition),
           snapshot.elapsed > target + pastMargin {
            remember(snapshot)
            emit(.skipped(
                title: title,
                artist: snapshot.artist,
                app: snapshot.app,
                reason: .alreadyPastTarget(elapsed: snapshot.elapsed, target: target)
            ))
            return
        }

        _ = seek(target)
        lastSeekKey = key
        lastSeekTitle = title
        lastSeekHadEmptyArtist = (snapshot.artist ?? "").isEmpty
        lastSeekAt = now()
        remember(snapshot)
        recordJump(title, target)
        onSeek?(title, target)
        emit(.jumped(
            title: title,
            artist: snapshot.artist,
            app: snapshot.app,
            target: target,
            duration: snapshot.duration,
            previousElapsed: snapshot.elapsed,
            manual: false
        ))
    }

    private func emit(_ event: WatcherEvent) {
        onEvent?(event)
        onState?(event.logMessage)
    }

    private func positionBelongsToNewTrack(_ snapshot: Snapshot, previousPosition: Double) -> Bool {
        guard snapshot.elapsed >= 0, snapshot.elapsed <= snapshot.duration else { return false }
        return abs(snapshot.elapsed - previousPosition) > 1
    }

    private func remember(_ snapshot: Snapshot) {
        lastElapsed = snapshot.elapsed
        lastDuration = snapshot.duration
    }
}
