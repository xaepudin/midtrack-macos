import MidtrackKit
import SwiftUI

/// Interactive, scrubbable playback timeline displaying current elapsed time
/// alongside Midtrack's signature amber jump marker (Time/Percent) or zone (Random).
struct TrackTimelineView: View {
    let elapsed: Double
    let duration: Double
    let marker: Double?
    let band: ClosedRange<Double>?
    var compact: Bool = false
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
        VStack(spacing: compact ? 5 : 6) {
            GeometryReader { geometry in
                let width = max(1, geometry.size.width)
                let trackHeight: CGFloat = (isHovering || dragPosition != nil) ? 7 : 5

                ZStack(alignment: .leading) {
                    // Base rail
                    Capsule()
                        .fill(Color.primary.opacity(0.11))
                        .frame(height: trackHeight)

                    // Random window band (amber signature accent)
                    if let band, duration > 0 {
                        let startX = width * fraction(band.lowerBound)
                        let bandWidth = max(3, width * fraction(band.upperBound - band.lowerBound))
                        Capsule()
                            .fill(Color.orange.opacity(0.28))
                            .overlay(
                                Capsule().strokeBorder(Color.orange.opacity(0.55), lineWidth: 1)
                            )
                            .frame(width: bandWidth, height: trackHeight + 2)
                            .offset(x: startX)
                    }

                    // Elapsed playback fill (neutral primary so it harmonizes with any accent)
                    Capsule()
                        .fill(Color.primary.opacity(dragPosition != nil ? 0.85 : 0.68))
                        .frame(width: max(0, width * fraction(displayedElapsed)), height: trackHeight)

                    // Fixed jump target pin (amber midpoint needle echoing app icon)
                    if let marker, duration > 0 {
                        let pinX = max(0, min(width - 2.5, width * fraction(marker) - 1.25))
                        Capsule()
                            .fill(Color.orange)
                            .frame(width: 2.5, height: 13)
                            .shadow(color: .orange.opacity(0.35), radius: 2)
                            .offset(x: pinX)
                    }

                    // Subtle scrub handle on hover or drag
                    if canScrub && (isHovering || dragPosition != nil), duration > 0 {
                        let thumbX = max(0, min(width - 11, width * fraction(displayedElapsed) - 5.5))
                        Circle()
                            .fill(Color(nsColor: .controlBackgroundColor))
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.55), lineWidth: 1.5))
                            .frame(width: 11, height: 11)
                            .shadow(color: .black.opacity(0.22), radius: 2, y: 1)
                            .offset(x: thumbX)
                    }
                }
                .frame(height: 16)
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
            .frame(height: 16)
            .animation(.easeOut(duration: 0.12), value: isHovering)

            // Timecode & target footer
            HStack(spacing: 6) {
                Text(SeekLogic.format(displayedElapsed))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(dragPosition != nil ? .primary : .secondary)

                Spacer(minLength: 4)

                if let hover = hoverPosition, dragPosition == nil, canScrub {
                    Text("Seek to \(SeekLogic.format(hover))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let targetText {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 5, height: 5)
                            .accessibilityHidden(true)
                        Text(targetText)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Text(duration > 0 ? SeekLogic.format(duration) : "--:--")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Track timeline")
        .accessibilityValue(accessibilitySummary)
        .help(canScrub
              ? "Click or drag to seek. The orange indicator shows where Midtrack jumps."
              : "Track playback progress and jump target.")
    }

    private var targetText: String? {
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
        if let marker {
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
