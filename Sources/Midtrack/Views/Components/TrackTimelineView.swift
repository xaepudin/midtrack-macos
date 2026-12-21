import MidtrackKit
import SwiftUI

/// Interactive, scrubbable playback timeline displaying current elapsed time
/// alongside Midtrack Studio's signature amber jump marker, random zone, or active A-B loop range.
struct TrackTimelineView: View {
    let elapsed: Double
    let duration: Double
    let marker: Double?
    let band: ClosedRange<Double>?
    var loopBand: ClosedRange<Double>? = nil
    var compact: Bool = false
    var showFooter: Bool = true
    var onScrub: ((Double) -> Void)? = nil

    @State private var dragPosition: Double?
    @State private var hoverPosition: Double?
    @State private var isHovering = false

    private var displayedElapsed: Double {
        dragPosition ?? elapsed
    }

    private var canScrub: Bool {
        onScrub != nil && duration > 1
    }

    var body: some View {
        VStack(spacing: compact ? 4 : 6) {
            GeometryReader { geometry in
                let width = max(1, geometry.size.width)
                let trackHeight: CGFloat = (isHovering || dragPosition != nil) ? 7 : 5

                ZStack(alignment: .leading) {
                    // Base rail
                    Capsule()
                        .fill(MidtrackTheme.onSurfaceVariant.opacity(0.20))
                        .frame(height: trackHeight)

                    // Active A-B loop band (takes visual precedence over random band/marker)
                    if let loopBand, duration > 0 {
                        let startX = width * fraction(loopBand.lowerBound)
                        let endX = width * fraction(loopBand.upperBound)
                        let bandWidth = max(4, endX - startX)
                        Capsule()
                            .fill(MidtrackTheme.amber.opacity(0.32))
                            .overlay(
                                Capsule().strokeBorder(MidtrackTheme.amber.opacity(0.85), lineWidth: 1)
                            )
                            .frame(width: bandWidth, height: trackHeight + 2)
                            .offset(x: startX)

                        // Subtle A & B boundary ticks
                        Capsule()
                            .fill(MidtrackTheme.amber)
                            .frame(width: 2.5, height: 12)
                            .offset(x: max(0, startX - 1.25))
                        Capsule()
                            .fill(MidtrackTheme.amber)
                            .frame(width: 2.5, height: 12)
                            .offset(x: min(width - 2.5, endX - 1.25))
                    } else if let band, duration > 0 {
                        // Random window band
                        let startX = width * fraction(band.lowerBound)
                        let bandWidth = max(3, width * fraction(band.upperBound - band.lowerBound))
                        Capsule()
                            .fill(MidtrackTheme.amber.opacity(0.26))
                            .overlay(
                                Capsule().strokeBorder(MidtrackTheme.amber.opacity(0.55), lineWidth: 1)
                            )
                            .frame(width: bandWidth, height: trackHeight + 2)
                            .offset(x: startX)
                    }

                    // Elapsed playback fill
                    Capsule()
                        .fill(MidtrackTheme.primary.opacity(dragPosition != nil ? 1.0 : 0.85))
                        .frame(width: max(0, width * fraction(displayedElapsed)), height: trackHeight)

                    // Fixed jump target pin (hidden when an A-B loop overrides Auto-jump)
                    if loopBand == nil, let marker, duration > 0 {
                        let pinX = max(0, min(width - 2.5, width * fraction(marker) - 1.25))
                        Capsule()
                            .fill(MidtrackTheme.amber)
                            .frame(width: 2.5, height: 13)
                            .shadow(color: MidtrackTheme.amber.opacity(0.35), radius: 2)
                            .offset(x: pinX)
                    }

                    // Subtle scrub handle on hover or drag
                    if canScrub && (isHovering || dragPosition != nil), duration > 0 {
                        let thumbX = max(0, min(width - 11, width * fraction(displayedElapsed) - 5.5))
                        Circle()
                            .fill(MidtrackTheme.card)
                            .overlay(Circle().strokeBorder(MidtrackTheme.primary, lineWidth: 1.8))
                            .frame(width: 11, height: 11)
                            .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
                            .offset(x: thumbX)
                    }
                }
                .frame(height: 14)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    guard canScrub else { return }
                    switch phase {
                    case .active(let location):
                        isHovering = true
                        hoverPosition = seconds(at: location.x, width: width)
                    case .ended:
                        isHovering = false
                        hoverPosition = nil
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard canScrub else { return }
                            dragPosition = seconds(at: value.location.x, width: width)
                        }
                        .onEnded { value in
                            guard canScrub else { return }
                            let target = seconds(at: value.location.x, width: width)
                            dragPosition = nil
                            onScrub?(target)
                        }
                )
            }
            .frame(height: 14)
            .animation(.easeOut(duration: 0.12), value: isHovering)

            if showFooter {
                HStack(spacing: 6) {
                    Text(SeekLogic.format(displayedElapsed))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(dragPosition != nil ? MidtrackTheme.onSurface : MidtrackTheme.onSurfaceVariant)

                    Spacer(minLength: 4)

                    if let hover = hoverPosition, dragPosition == nil, canScrub {
                        Text("Seek to \(SeekLogic.format(hover))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                            .lineLimit(1)
                    } else if let targetText {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(MidtrackTheme.amber)
                                .frame(width: 5, height: 5)
                                .accessibilityHidden(true)
                            Text(targetText)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(loopBand != nil ? MidtrackTheme.amber : MidtrackTheme.onSurfaceVariant)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    Text(duration > 0 ? SeekLogic.format(duration) : "--:--")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Track timeline")
        .accessibilityValue(accessibilitySummary)
        .help(canScrub
              ? "Click or drag to seek. The amber indicator shows the jump target or active A-B loop."
              : "Track playback progress and jump target.")
    }

    private var targetText: String? {
        if let loopBand {
            return "Loop \(LoopRules.formatTimestamp(loopBand.lowerBound))–\(LoopRules.formatTimestamp(loopBand.upperBound))"
        }
        if let marker {
            return "Jump → \(SeekLogic.format(marker))"
        }
        if let band {
            return "Window \(SeekLogic.format(band.lowerBound))–\(SeekLogic.format(band.upperBound))"
        }
        return nil
    }

    private var accessibilitySummary: String {
        var parts = ["\(SeekLogic.format(displayedElapsed)) of \(SeekLogic.format(duration))"]
        if let loopBand {
            parts.append("looping from \(LoopRules.formatTimestamp(loopBand.lowerBound)) to \(LoopRules.formatTimestamp(loopBand.upperBound))")
        } else if let marker {
            parts.append("next jump at \(SeekLogic.format(marker))")
        } else if let band {
            parts.append("random jump window \(SeekLogic.format(band.lowerBound)) to \(SeekLogic.format(band.upperBound))")
        }
        return parts.joined(separator: ", ")
    }

    private func fraction(_ seconds: Double) -> Double {
        guard duration > 0 else { return 0 }
        return max(0, min(1, seconds / duration))
    }

    private func seconds(at x: CGFloat, width: CGFloat) -> Double {
        guard duration > 0, width > 0 else { return 0 }
        let ratio = max(0, min(1, Double(x / width)))
        return ratio * duration
    }
}
