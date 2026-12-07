import SwiftUI

/// Native-proportioned two-thumb range slider for Midtrack's Random jump window.
/// Handles may cross each other; the window is always the ordered range between them.
struct PercentRangeSlider: View {
    @Binding var start: Int
    @Binding var end: Int
    var tint: Color = .orange

    private let bounds = 1...99
    private let thumbSize: CGFloat = 16
    private let trackHeight: CGFloat = 4
    private let spaceName = "midtrackPercentRange"

    @State private var activeThumb: Thumb?
    @State private var hoveredThumb: Thumb?

    private enum Thumb {
        case start
        case end
    }

    var body: some View {
        GeometryReader { geometry in
            let usable = max(1, geometry.size.width - thumbSize)
            let startX = thumbSize / 2 + usable * fraction(start)
            let endX = thumbSize / 2 + usable * fraction(end)
            let lowX = min(startX, endX)
            let highX = max(startX, endX)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.12))
                    .frame(height: trackHeight)
                    .padding(.horizontal, thumbSize / 2)

                Capsule()
                    .fill(tint)
                    .frame(width: max(0, highX - lowX), height: trackHeight)
                    .offset(x: lowX)

                thumbView(for: .start, at: startX, usable: usable)
                    .zIndex(activeThumb == .start ? 2 : 1)
                thumbView(for: .end, at: endX, usable: usable)
                    .zIndex(activeThumb == .end ? 2 : 1)
            }
            .coordinateSpace(.named(spaceName))
        }
        .frame(height: thumbSize + 4)
        .accessibilityElement(children: .contain)
        .help("Drag either handle to set the random jump window. Handles may cross.")
    }

    private func thumbView(for thumb: Thumb, at x: CGFloat, usable: CGFloat) -> some View {
        let isStart = thumb == .start
        let value = isStart ? start : end
        let other = isStart ? end : start
        let role = value <= other ? "lower" : "upper"
        let isPressed = activeThumb == thumb
        let isHovered = hoveredThumb == thumb

        return Circle()
            .fill(Color.white)
            .overlay(
                Circle().strokeBorder(
                    isPressed ? tint : Color.primary.opacity(isHovered ? 0.28 : 0.16),
                    lineWidth: isPressed ? 1.5 : 1
                )
            )
            .frame(width: thumbSize, height: thumbSize)
            .scaleEffect(isPressed ? 1.08 : 1.0)
            .shadow(color: .black.opacity(isPressed ? 0.25 : 0.16), radius: isPressed ? 3 : 1.5, y: 1)
            .offset(x: x - thumbSize / 2)
            .onHover { hovering in
                hoveredThumb = hovering ? thumb : (hoveredThumb == thumb ? nil : hoveredThumb)
            }
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(spaceName))
                    .onChanged { drag in
                        activeThumb = thumb
                        let updated = valueAt(x: drag.location.x, usable: usable)
                        if isStart {
                            if updated != start { start = updated }
                        } else if updated != end {
                            end = updated
                        }
                    }
                    .onEnded { _ in
                        activeThumb = nil
                    }
            )
            .animation(.easeOut(duration: 0.1), value: isPressed)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Random window \(role) bound")
            .accessibilityValue("\(value) percent")
            .accessibilityHint("Drag or adjust to move this handle")
            .accessibilityAdjustableAction { direction in
                adjust(isStart: isStart, by: direction == .increment ? 1 : -1)
            }
    }

    private func valueAt(x: CGFloat, usable: CGFloat) -> Int {
        let clampedX = min(max(x - thumbSize / 2, 0), usable)
        let span = CGFloat(bounds.upperBound - bounds.lowerBound)
        let stepped = Int((clampedX / usable * span).rounded()) + bounds.lowerBound
        return min(max(stepped, bounds.lowerBound), bounds.upperBound)
    }

    private func adjust(isStart: Bool, by delta: Int) {
        if isStart {
            start = min(max(start + delta, bounds.lowerBound), bounds.upperBound)
        } else {
            end = min(max(end + delta, bounds.lowerBound), bounds.upperBound)
        }
    }

    private func fraction(_ value: Int) -> CGFloat {
        let span = CGFloat(bounds.upperBound - bounds.lowerBound)
        let clamped = min(max(value, bounds.lowerBound), bounds.upperBound)
        return CGFloat(clamped - bounds.lowerBound) / span
    }
}
