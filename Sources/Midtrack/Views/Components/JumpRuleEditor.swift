import MidtrackKit
import SwiftUI

/// Shared Midtrack Studio Jump Target stage:
/// - Pill segmented mode switcher (`Time` · `Percent` · `Random`)
/// - Hero tabular readout (click to open `ExactValuePopover`)
/// - Interactive 44-bar `WaveformScrubberView`
/// - Quick preset chips
///
/// Reused across `JumpView`, `PanelView` (compact), and `PlayerRuleEditorSheet`.
struct JumpRuleEditor: View {
    @Binding var mode: Prefs.Mode
    @Binding var absoluteSeconds: Int
    @Binding var relativePercent: Int
    @Binding var randomMin: Int
    @Binding var randomMax: Int
    var compact: Bool = false

    @State private var showExactPopover = false
    @State private var isHoveringReadout = false

    private static let timeMinSec = 5
    private static let timeMaxSec = 180
    private static let timeStepSec = 5

    var body: some View {
        VStack(spacing: compact ? 10 : 14) {
            StudioSegmentedPicker(
                options: Prefs.Mode.allCases,
                selection: $mode,
                title: { $0.title },
                systemImage: { $0.systemImage },
                compact: compact
            )

            // Hero tabular readout (clickable for exact entry)
            VStack(spacing: compact ? 2 : 4) {
                Button {
                    showExactPopover = true
                } label: {
                    HStack(spacing: 6) {
                        Text(heroReadoutText)
                            .font(.system(size: compact ? 26 : 38, weight: .bold).monospacedDigit())
                            .foregroundStyle(MidtrackTheme.onSurface)
                        Image(systemName: "pencil")
                            .font(.system(size: compact ? 12 : 14, weight: .semibold))
                            .foregroundStyle(MidtrackTheme.onSurfaceVariant.opacity(isHoveringReadout ? 1 : 0.65))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isHoveringReadout ? MidtrackTheme.surfaceHigh : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .onHover { isHoveringReadout = $0 }
                .help("Click to enter an exact jump value")
                .popover(isPresented: $showExactPopover, arrowEdge: .bottom) {
                    ExactValuePopover(
                        mode: mode,
                        absoluteSeconds: absoluteSeconds,
                        relativePercent: relativePercent,
                        randomMin: randomMin,
                        randomMax: randomMax,
                        onApplyTime: { absoluteSeconds = $0 },
                        onApplyPercent: { relativePercent = $0 },
                        onApplyRandom: { lo, hi in
                            randomMin = lo
                            randomMax = hi
                        }
                    )
                }

                if !compact {
                    Text(captionText)
                        .font(.callout)
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                }
            }
            .padding(.top, compact ? 0 : 4)

            // Signature interactive 44-bar waveform scrubber
            waveformScrubber

            // Quick preset chips
            presetRow
        }
    }

    @ViewBuilder
    private var waveformScrubber: some View {
        switch mode {
        case .absolute:
            let clampedMax = max(Self.timeMaxSec, absoluteSeconds)
            WaveformScrubberView(
                mode: .single(
                    value: absoluteSeconds,
                    min: Self.timeMinSec,
                    max: clampedMax,
                    step: Self.timeStepSec
                ) { next in
                    absoluteSeconds = next
                },
                compact: compact
            )

        case .relative:
            WaveformScrubberView(
                mode: .single(
                    value: relativePercent,
                    min: 1,
                    max: 99,
                    step: 1
                ) { next in
                    relativePercent = next
                },
                compact: compact
            )

        case .random:
            let lo = min(randomMin, randomMax)
            let hi = max(randomMin, randomMax)
            WaveformScrubberView(
                mode: .range(
                    low: lo,
                    high: hi,
                    min: 1,
                    max: 99,
                    minGap: 5,
                    showLabels: false,
                    playhead: nil,
                    onChange: { newLo, newHi in
                        randomMin = newLo
                        randomMax = newHi
                    },
                    onThumbDrag: nil,
                    onThumbRelease: nil
                ),
                compact: compact
            )
        }
    }

    private var presetRow: some View {
        HStack(spacing: 6) {
            switch mode {
            case .absolute:
                ForEach(SeekPresets.time) { preset in
                    StudioChipButton(
                        label: preset.label,
                        isSelected: absoluteSeconds == preset.seconds
                    ) {
                        withAnimation(.easeOut(duration: 0.18)) {
                            absoluteSeconds = preset.seconds
                        }
                    }
                }
            case .relative:
                ForEach(SeekPresets.percent) { preset in
                    StudioChipButton(
                        label: preset.label,
                        isSelected: relativePercent == preset.percent
                    ) {
                        withAnimation(.easeOut(duration: 0.18)) {
                            relativePercent = preset.percent
                        }
                    }
                }
            case .random:
                let lo = min(randomMin, randomMax)
                let hi = max(randomMin, randomMax)
                ForEach(SeekPresets.random) { preset in
                    StudioChipButton(
                        label: preset.label,
                        isSelected: lo == preset.minPercent && hi == preset.maxPercent
                    ) {
                        withAnimation(.easeOut(duration: 0.18)) {
                            randomMin = preset.minPercent
                            randomMax = preset.maxPercent
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private var heroReadoutText: String {
        switch mode {
        case .absolute:
            return SeekLogic.format(Double(absoluteSeconds))
        case .relative:
            return "\(relativePercent)%"
        case .random:
            let lo = min(randomMin, randomMax)
            let hi = max(randomMin, randomMax)
            return "\(lo)–\(hi)%"
        }
    }

    private var captionText: String {
        switch mode {
        case .absolute:
            return "Jump to \(SeekLogic.format(Double(absoluteSeconds))) into each new song"
        case .relative:
            return "Jump \(relativePercent)% into each new song"
        case .random:
            let lo = min(randomMin, randomMax)
            let hi = max(randomMin, randomMax)
            return "Pick a random spot between \(lo)% and \(hi)%"
        }
    }
}
