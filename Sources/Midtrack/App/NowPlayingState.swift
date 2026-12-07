import Foundation
import MidtrackKit
import Observation

/// High-frequency now-playing state observed only by live timeline/track views.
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
    /// Where the next jump lands for fixed Time/Percent rules.
    var marker: Double?
    /// Range where a Random jump can land.
    var band: ClosedRange<Double>?
    /// Pre-click readiness of "Jump Now".
    var eligibility: JumpEligibility = .noMedia

    var hasTrack: Bool { !title.isEmpty }
    var isPlaying: Bool { hasTrack && rate > 0 }

    func update(with snapshot: JXAReader.Snapshot?,
                settings: SeekSettings,
                eligibility: JumpEligibility) {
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

        guard newDuration > 2 else {
            if marker != nil { marker = nil }
            if band != nil { band = nil }
            return
        }

        switch settings.mode {
        case .absolute, .relative:
            let computed = SeekLogic.computeTarget(duration: newDuration, settings: settings)
            if marker != computed { marker = computed }
            if band != nil { band = nil }
        case .random:
            let window = settings.window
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
        if marker != nil { marker = nil }
        if band != nil { band = nil }
        if self.eligibility != eligibility { self.eligibility = eligibility }
    }
}
