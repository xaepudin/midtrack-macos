import Foundation
import MidtrackKit
import Observation

/// High-frequency now-playing state observed only by live timeline/dock views.
///
/// Kept separate from `AppModel` and updated only while a UI surface is visible,
/// so background playback never causes unnecessary SwiftUI invalidations.
@Observable
@MainActor
final class NowPlayingState {
    var app = ""
    var title = ""
    var artist = ""
    var elapsed: Double = 0
    var duration: Double = 0
    var rate: Double = 0
    var timestamp: Double = -1
    /// Where the next jump lands for fixed Time/Percent rules.
    var marker: Double?
    /// Range where a Random jump can land.
    var band: ClosedRange<Double>?
    /// Pre-click readiness of "Jump Now".
    var eligibility: JumpEligibility = .noMedia
    /// Currently active A-B loop rule ID matching this track, if looping.
    var activeLoopRuleId: String?
    /// Compact range label for the active loop (e.g. `"0:45–1:20"`).
    var activeLoopRangeLabel: String?
    /// Clamped effective `(A...B)` bounds in seconds when looping.
    var activeLoopBounds: ClosedRange<Double>?
    /// If a loop rule matches this track but is currently disabled/paused, its range label.
    var pausedMatchingLoopRange: String?
    /// Whether the active player has a custom per-app jump rule.
    var hasCustomPlayerRule = false
    /// Compact mode label of the active player's custom jump rule (e.g. `"1:00"` or `"25%"`).
    var customRuleLabel: String?

    var hasTrack: Bool { !title.isEmpty }
    var isPlaying: Bool { hasTrack && rate > 0 }
    var isLoopingNow: Bool { activeLoopRuleId != nil && activeLoopRangeLabel != nil }

    /// Extrapolated playback position at `date`.
    func estimatedElapsed(at date: Date = Date()) -> Double {
        SeekLogic.estimateElapsed(
            elapsed: elapsed,
            rate: rate,
            timestamp: timestamp,
            now: date,
            duration: duration
        )
    }

    func update(
        with snapshot: JXAReader.Snapshot?,
        effectiveSettings: SeekSettings,
        hasCustomRule: Bool,
        activeLoop: LoopRule?,
        activeLoopBounds: (start: Double, end: Double)?,
        pausedMatchingLoop: LoopRule?,
        eligibility: JumpEligibility
    ) {
        self.eligibility = eligibility

        guard let snapshot, snapshot.identity != nil else {
            reset(eligibility: eligibility)
            return
        }

        let newApp = snapshot.app ?? ""
        let newTitle = snapshot.title ?? ""
        let newArtist = snapshot.artist ?? ""
        let newElapsed = max(0, snapshot.elapsed)
        let newDuration = max(0, snapshot.duration)

        if app != newApp { app = newApp }
        if title != newTitle { title = newTitle }
        if artist != newArtist { artist = newArtist }
        if abs(elapsed - newElapsed) > 0.05 { elapsed = newElapsed }
        if abs(duration - newDuration) > 0.05 { duration = newDuration }
        if rate != snapshot.rate { rate = snapshot.rate }
        if timestamp != snapshot.timestamp { timestamp = snapshot.timestamp }

        if activeLoopRuleId != activeLoop?.id { activeLoopRuleId = activeLoop?.id }
        if activeLoopRangeLabel != activeLoop?.rangeLabel { activeLoopRangeLabel = activeLoop?.rangeLabel }
        let nextLoopClosed: ClosedRange<Double>? = activeLoopBounds.map { $0.start...$0.end }
        if self.activeLoopBounds != nextLoopClosed { self.activeLoopBounds = nextLoopClosed }

        let nextPausedRange = (activeLoop == nil) ? pausedMatchingLoop?.rangeLabel : nil
        if pausedMatchingLoopRange != nextPausedRange { pausedMatchingLoopRange = nextPausedRange }

        if hasCustomPlayerRule != hasCustomRule { hasCustomPlayerRule = hasCustomRule }
        let nextCustomLabel = hasCustomRule ? SeekLogic.compactModeLabel(effectiveSettings) : nil
        if customRuleLabel != nextCustomLabel { customRuleLabel = nextCustomLabel }

        guard newDuration > 2 else {
            if marker != nil { marker = nil }
            if band != nil { band = nil }
            return
        }

        switch effectiveSettings.mode {
        case .absolute, .relative:
            let computed = SeekLogic.computeTarget(duration: newDuration, settings: effectiveSettings)
            if marker != computed { marker = computed }
            if band != nil { band = nil }
        case .random:
            let window = effectiveSettings.window
            let computed = (newDuration * Double(window.lowerBound) / 100)...(newDuration * Double(window.upperBound) / 100)
            if marker != nil { marker = nil }
            if band != computed { band = computed }
        }
    }

    func reset(eligibility: JumpEligibility = .noMedia) {
        if !app.isEmpty { app = "" }
        if !title.isEmpty { title = "" }
        if !artist.isEmpty { artist = "" }
        if elapsed != 0 { elapsed = 0 }
        if duration != 0 { duration = 0 }
        if rate != 0 { rate = 0 }
        if timestamp != -1 { timestamp = -1 }
        if marker != nil { marker = nil }
        if band != nil { band = nil }
        if activeLoopRuleId != nil { activeLoopRuleId = nil }
        if activeLoopRangeLabel != nil { activeLoopRangeLabel = nil }
        if activeLoopBounds != nil { activeLoopBounds = nil }
        if pausedMatchingLoopRange != nil { pausedMatchingLoopRange = nil }
        if hasCustomPlayerRule { hasCustomPlayerRule = false }
        if customRuleLabel != nil { customRuleLabel = nil }
        if self.eligibility != eligibility { self.eligibility = eligibility }
    }
}
