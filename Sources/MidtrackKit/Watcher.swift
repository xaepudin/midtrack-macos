import Foundation

/// Decides when a track change deserves an Auto-jump or an A-B loop seek.
///
/// The rules baseline whatever is playing at launch, wait for a length when required,
/// never seek the same track twice inside the dedup window, honour A-B loop precedence
/// (which overrides Auto-jump and app scope), per-app jump rules, guardrails, and
/// only trust a position that clearly belongs to the new track.
public final class Watcher {
    public typealias Snapshot = JXAReader.Snapshot

    /// Called after a successful jump or initial loop seek (automatic or manual).
    public var onSeek: ((String, Double) -> Void)?
    /// Structured event emitted on every decision for UI, Activity history, and logs.
    public var onEvent: ((WatcherEvent) -> Void)?
    /// Human-readable log line for every decision.
    public var onState: ((String) -> Void)?

    /// Injected so tests can observe decisions without touching the real
    /// private API, the clock, or user preferences.
    public var seek: (Double) -> Bool = { MediaRemote.seek(to: $0) }
    public var settings: () -> SeekSettings = { .current }
    public var playerRule: (String?) -> PlayerRule? = { Prefs.playerRule(for: $0) }
    public var isEnabled: () -> Bool = { Prefs.effectiveJumpEnabled }
    public var isLoopsEnabled: () -> Bool = { Prefs.effectiveLoopsEnabled }
    public var loopRules: () -> [LoopRule] = { Prefs.loopRules }
    public var isAuditioningLoop: () -> Bool = { false }
    public var ignoresPlayer: (String?) -> Bool = { !Prefs.isPlayerAllowed($0) }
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

    /// Currently active A-B loop rule matching the playing track, if any.
    public private(set) var activeLoopRule: LoopRule?
    /// Effective clamped `(start, end)` bounds for `activeLoopRule`.
    public private(set) var activeLoopBounds: (start: Double, end: Double)?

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
    private var lastLoopSeekAt = Date.distantPast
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
                clearActiveLoop()
            }
            return
        }

        noMediaSince = nil
        let estimated = SeekLogic.estimateElapsed(
            elapsed: snapshot.elapsed,
            rate: snapshot.rate,
            timestamp: snapshot.timestamp,
            now: currentTime,
            duration: snapshot.duration
        )

        // 1. A-B Loop precedence: matching enabled loop rules run even if the app is
        // excluded from Auto-jump or Auto-jump is off.
        if isLoopsEnabled(),
           let matchedLoop = LoopRules.findMatchingRule(
               loopRules(),
               player: snapshot.app,
               trackTitle: snapshot.title
           ),
           let bounds = LoopRules.effectiveBounds(for: matchedLoop, duration: snapshot.duration) {
            ignoredPlayer = nil
            pendingKey = nil

            guard let previous = lastKey else {
                // Baseline at launch: attach loop monitoring without yanking mid-track unless at/past B.
                lastKey = key
                lastElapsed = estimated
                lastDuration = snapshot.duration
                baselineTitle = snapshot.title
                baselineAt = currentTime
                activeLoopRule = matchedLoop
                activeLoopBounds = bounds
                emit(.baseline(title: snapshot.title ?? "", artist: snapshot.artist, app: snapshot.app))
                checkLoopBoundary(snapshot: snapshot, bounds: bounds, estimatedElapsed: estimated, at: currentTime)
                return
            }

            if key == previous {
                lastElapsed = estimated
                if snapshot.duration > 0 { lastDuration = snapshot.duration }
                activeLoopRule = matchedLoop
                activeLoopBounds = bounds
                checkLoopBoundary(snapshot: snapshot, bounds: bounds, estimatedElapsed: estimated, at: currentTime)
                return
            }

            // Absorb same-title metadata re-post right after launch baseline.
            if snapshot.title == baselineTitle, currentTime.timeIntervalSince(baselineAt) < baselineAbsorbWindow {
                lastKey = key
                lastElapsed = estimated
                lastDuration = snapshot.duration
                activeLoopRule = matchedLoop
                activeLoopBounds = bounds
                emit(.absorbedRepost(title: snapshot.title ?? ""))
                return
            }

            // New track matched an A-B loop rule -> seek immediately to A and override Auto-jump.
            lastKey = key
            lastElapsed = estimated
            lastDuration = snapshot.duration
            activeLoopRule = matchedLoop
            activeLoopBounds = bounds
            performLoopSeek(snapshot: snapshot, bounds: bounds, manual: false, recordEvent: true, at: currentTime)
            return
        }

        // No matching loop rule for this track.
        clearActiveLoop()

        // 2. App scope / deny-list check: ignore disallowed sessions outright without
        // disturbing the baseline so a browser video never makes a real song look new again.
        guard !ignoresPlayer(snapshot.app) else {
            if ignoredPlayer != snapshot.app {
                ignoredPlayer = snapshot.app
                emit(.ignoredPlayer(app: snapshot.app))
            }
            return
        }
        ignoredPlayer = nil

        // 3. A track that appeared before its length was known: judge it as soon as
        // the length shows up.
        if let pendingKey, pendingKey == key, SeekLogic.hasLength(snapshot.duration) {
            self.pendingKey = nil
            doSeek(snapshot, autoNext: pendingAutoNext, previousPosition: pendingPreviousPosition)
            return
        }

        guard let previous = lastKey else {
            // Baseline — never jump the track that was already playing at launch.
            lastKey = key
            lastElapsed = estimated
            lastDuration = snapshot.duration
            baselineTitle = snapshot.title
            baselineAt = currentTime
            emit(.baseline(title: snapshot.title ?? "", artist: snapshot.artist, app: snapshot.app))
            return
        }

        if key == previous {
            lastElapsed = estimated
            if snapshot.duration > 0 { lastDuration = snapshot.duration }
            return
        }

        // Absorb a re-post of the baseline track right after launch when fuller
        // metadata (artist or corrected duration) arrives a moment later.
        if snapshot.title == baselineTitle, currentTime.timeIntervalSince(baselineAt) < baselineAbsorbWindow {
            lastKey = key
            lastElapsed = estimated
            lastDuration = snapshot.duration
            emit(.absorbedRepost(title: snapshot.title ?? ""))
            return
        }

        // Track change. A track that ended on its own is judged differently from
        // one the user skipped away from.
        let autoNext = lastDuration > 0 && lastElapsed >= lastDuration - 3.0
        let previousPosition = lastElapsed
        let rule = effectiveSettings(for: snapshot.app)
        if !SeekLogic.hasLength(snapshot.duration) && !SeekLogic.canSeekWithoutDuration(rule) {
            pendingKey = key
            pendingAutoNext = autoNext
            pendingPreviousPosition = previousPosition
            lastKey = key
            lastElapsed = estimated
            emit(.waitingForDuration(title: snapshot.title ?? "?", app: snapshot.app))
            return
        }
        lastKey = key
        doSeek(snapshot, autoNext: autoNext, previousPosition: previousPosition)
    }

    // MARK: - Live A-B Loop Evaluation & Adaptive Timer

    /// Re-evaluates active A-B loop state after rules or toggles change.
    /// When `seekIfOutsideBounds` is true and playback lies outside `[A, B)`, seeks immediately to A.
    public func evaluateActiveLoop(for snapshot: Snapshot?, seekIfOutsideBounds: Bool) {
        let currentTime = now()
        guard isLoopsEnabled(),
              let snapshot,
              snapshot.identity != nil,
              let rule = LoopRules.findMatchingRule(
                  loopRules(),
                  player: snapshot.app,
                  trackTitle: snapshot.title
              ),
              let bounds = LoopRules.effectiveBounds(for: rule, duration: snapshot.duration) else {
            clearActiveLoop()
            return
        }

        activeLoopRule = rule
        activeLoopBounds = bounds

        if seekIfOutsideBounds {
            let pos = SeekLogic.estimateElapsed(
                elapsed: snapshot.elapsed,
                rate: snapshot.rate,
                timestamp: snapshot.timestamp,
                now: currentTime,
                duration: snapshot.duration
            )
            if pos < bounds.start || pos >= bounds.end {
                performLoopSeek(snapshot: snapshot, bounds: bounds, manual: false, recordEvent: true, at: currentTime)
            }
        }
    }

    /// Invoked by an adaptive timer between reader snapshots for tight loop-back precision.
    /// Returns the recommended delay until the next check while looping & playing, or `nil` if idle.
    public func checkActiveLoopTimerTick(for snapshot: Snapshot?) -> TimeInterval? {
        guard isLoopsEnabled(),
              let rule = activeLoopRule,
              let snapshot,
              snapshot.identity != nil,
              snapshot.rate > 0,
              let bounds = LoopRules.effectiveBounds(for: rule, duration: snapshot.duration) else {
            return nil
        }

        activeLoopBounds = bounds
        let currentTime = now()
        if isAuditioningLoop() || currentTime.timeIntervalSince(lastLoopSeekAt) < LoopRules.loopSeekCooldownSeconds {
            return 0.25
        }

        let pos = SeekLogic.estimateElapsed(
            elapsed: snapshot.elapsed,
            rate: snapshot.rate,
            timestamp: snapshot.timestamp,
            now: currentTime,
            duration: snapshot.duration
        )
        if LoopRules.shouldLoopBack(position: pos, start: bounds.start, end: bounds.end) {
            performLoopSeek(snapshot: snapshot, bounds: bounds, manual: false, recordEvent: false, at: currentTime)
            return 0.30
        }
        return LoopRules.nextCheckDelay(position: pos, end: bounds.end, rate: snapshot.rate)
    }

    // MARK: - Manual Actions

    /// Evaluates whether "Jump now" can run on `snapshot`, so the UI can reflect
    /// availability and show an accurate explanation before the user clicks.
    public func jumpEligibility(for snapshot: Snapshot?) -> JumpEligibility {
        guard let snapshot, snapshot.identity != nil else { return .noMedia }

        if isLoopsEnabled(),
           let matchedLoop = LoopRules.findMatchingRule(
               loopRules(),
               player: snapshot.app,
               trackTitle: snapshot.title
           ),
           let bounds = LoopRules.effectiveBounds(for: matchedLoop, duration: snapshot.duration) {
            return .readyForLoop(start: bounds.start, end: bounds.end)
        }

        guard isEnabled() else { return .paused }
        if ignoresPlayer(snapshot.app) {
            return .ignoredPlayer(snapshot.app ?? "That player")
        }
        var rule = effectiveSettings(for: snapshot.app)
        rule.minDurationSeconds = 0
        guard SeekLogic.hasLength(snapshot.duration) || SeekLogic.canSeekWithoutDuration(rule) else {
            return .unknownDuration
        }
        return .ready
    }

    /// Applies the active rule to the song already playing.
    /// If an enabled A-B loop matches, seeks straight to point A (even when Auto-jump is paused).
    @discardableResult
    public func jumpNow(_ snapshot: Snapshot?) -> String {
        guard let snapshot, let key = snapshot.identity, let title = snapshot.title else {
            return "Nothing is playing."
        }
        let currentTime = now()

        // A-B loop takes precedence for Jump Now -> Jump to A.
        if isLoopsEnabled(),
           let matchedLoop = LoopRules.findMatchingRule(
               loopRules(),
               player: snapshot.app,
               trackTitle: snapshot.title
           ),
           let bounds = LoopRules.effectiveBounds(for: matchedLoop, duration: snapshot.duration) {
            activeLoopRule = matchedLoop
            activeLoopBounds = bounds
            performLoopSeek(snapshot: snapshot, bounds: bounds, manual: true, recordEvent: true, at: currentTime)
            return WatcherEvent.looped(
                title: title,
                artist: snapshot.artist,
                app: snapshot.app,
                start: bounds.start,
                end: bounds.end,
                manual: true
            ).logMessage
        }

        guard isEnabled() else { return "Seek is off." }
        guard !ignoresPlayer(snapshot.app) else {
            return "\(snapshot.app ?? "That player") is on the ignore list."
        }
        var rule = effectiveSettings(for: snapshot.app)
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
        lastSeekAt = currentTime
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

    /// Restarts the currently playing track from `0:00` without triggering an automatic re-jump.
    @discardableResult
    public func restartTrack(_ snapshot: Snapshot?) -> String {
        guard let snapshot, let key = snapshot.identity, let title = snapshot.title else {
            return "Nothing is playing."
        }
        let currentTime = now()
        _ = seek(0)
        lastSeekKey = key
        lastSeekTitle = title
        lastSeekHadEmptyArtist = (snapshot.artist ?? "").isEmpty
        lastSeekAt = currentTime
        lastLoopSeekAt = currentTime
        let event = WatcherEvent.restarted(title: title, artist: snapshot.artist, app: snapshot.app)
        emit(event)
        return event.logMessage
    }

    /// Direct interactive scrub on the timeline to an explicit position in seconds.
    @discardableResult
    public func seekManual(to seconds: Double, snapshot: Snapshot?) -> Bool {
        guard let snapshot, SeekLogic.hasLength(snapshot.duration) else { return false }
        let clamped = min(max(seconds, 0), max(0, snapshot.duration - 1))
        lastLoopSeekAt = now()
        return seek(clamped)
    }

    /// Live seek during A-B loop auditioning; resets loop cooldown and dedup timestamps.
    @discardableResult
    public func seekLive(to seconds: Double, expectedPlayer: String?, snapshot: Snapshot?) -> Bool {
        guard let snapshot, snapshot.identity != nil else { return false }
        if let expectedPlayer, !expectedPlayer.isEmpty,
           let actual = snapshot.app,
           actual.caseInsensitiveCompare(expectedPlayer) != .orderedSame {
            return false
        }
        let maxPos = SeekLogic.hasLength(snapshot.duration) ? max(0, snapshot.duration - 0.5) : Double.greatestFiniteMagnitude
        let clamped = min(max(seconds, 0), maxPos)
        let currentTime = now()
        lastLoopSeekAt = currentTime
        lastSeekKey = snapshot.identity
        lastSeekAt = currentTime
        return seek(clamped)
    }

    // MARK: - Private Helpers

    private func effectiveSettings(for player: String?) -> SeekSettings {
        PlayerRules.effective(global: settings(), override: playerRule(player))
    }

    private func checkLoopBoundary(
        snapshot: Snapshot,
        bounds: (start: Double, end: Double),
        estimatedElapsed: Double,
        at currentTime: Date
    ) {
        guard snapshot.rate > 0 else { return }
        guard !isAuditioningLoop() else { return }
        guard currentTime.timeIntervalSince(lastLoopSeekAt) >= LoopRules.loopSeekCooldownSeconds else { return }
        if LoopRules.shouldLoopBack(position: estimatedElapsed, start: bounds.start, end: bounds.end) {
            performLoopSeek(snapshot: snapshot, bounds: bounds, manual: false, recordEvent: false, at: currentTime)
        }
    }

    private func performLoopSeek(
        snapshot: Snapshot,
        bounds: (start: Double, end: Double),
        manual: Bool,
        recordEvent: Bool,
        at currentTime: Date
    ) {
        let title = snapshot.title ?? "?"
        _ = seek(bounds.start)
        lastLoopSeekAt = currentTime
        lastSeekKey = snapshot.identity
        lastSeekTitle = title
        lastSeekHadEmptyArtist = (snapshot.artist ?? "").isEmpty
        lastSeekAt = currentTime

        if recordEvent {
            recordJump(title, bounds.start)
            onSeek?(title, bounds.start)
            emit(.looped(
                title: title,
                artist: snapshot.artist,
                app: snapshot.app,
                start: bounds.start,
                end: bounds.end,
                manual: manual
            ))
        } else {
            onState?("LOOP SEEK \(title) → \(LoopRules.formatTimestamp(bounds.start)) (end \(LoopRules.formatTimestamp(bounds.end)))")
        }
    }

    private func clearActiveLoop() {
        activeLoopRule = nil
        activeLoopBounds = nil
        lastLoopSeekAt = .distantPast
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

        let rule = effectiveSettings(for: snapshot.app)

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
