import AppKit
import SwiftUI

/// Interactive 44-bar audio waveform scrubber ported from `song-seeker`'s `WaveformScrubberView`:
/// - `.single`: dimmed skipped-intro bars to the left, vibrant signal bars to the right,
///   and a draggable warm-amber playhead needle.
/// - `.range`: two draggable warm-amber handles framing a translucent shaded landing zone
///   (used for Random jump windows and A-B Loop ranges with optional `"A"` / `"B"` badges
///   and a live playback cursor).
struct WaveformScrubberView: View {
    enum Mode {
        case single(
            value: Int,
            min: Int,
            max: Int,
            step: Int,
            onChange: (Int) -> Void
        )
        case range(
            low: Int,
            high: Int,
            min: Int,
            max: Int,
            minGap: Int,
            showLabels: Bool,
            playhead: Double?,
            onChange: (Int, Int) -> Void,
            onThumbDrag: ((Bool, Int) -> Void)?,
            onThumbRelease: ((Bool, Int) -> Void)?
        )
    }

    let mode: Mode
    var compact: Bool = false

    @State private var activeThumb: ActiveThumb = .none
    @State private var isHovering = false

    private enum ActiveThumb {
        case none
        case single
        case low
        case high
    }

    /// Organic 44-bar song amplitude envelope matching `song-seeker`.
    private static let amplitudes: [CGFloat] = [
        0.18, 0.24, 0.30, 0.22, 0.34, 0.42, 0.31, 0.48,
        0.55, 0.44, 0.62, 0.74, 0.66, 0.85, 0.96, 0.80,
        0.92, 0.72, 0.58, 0.68, 0.52, 0.46, 0.60, 0.76,
        0.88, 0.98, 0.84, 0.94, 0.78, 0.64, 0.82, 0.90,
        0.70, 0.58, 0.66, 0.50, 0.42, 0.48, 0.36, 0.30,
        0.26, 0.22, 0.18, 0.14,
    ]

    private var trackPaddingH: CGFloat { compact ? 14 : 18 }
    private var desiredHeight: CGFloat { compact ? 58 : 84 }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            Canvas { context, canvasSize in
                drawWaveform(in: &context, size: canvasSize)
            }
            .contentShape(Rectangle())
            .onHover { hovering in
                isHovering = hovering
                if hovering {
                    NSCursor.pointingHand.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        handleDragChanged(x: value.location.x, width: size.width)
                    }
                    .onEnded { value in
                        handleDragEnded(x: value.location.x, width: size.width)
                    }
            )
        }
        .frame(height: desiredHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityAdjustableAction { direction in
            handleAccessibilityAdjustment(direction: direction)
        }
    }

    // MARK: - Canvas Rendering

    private func drawWaveform(in context: inout GraphicsContext, size: CGSize) {
        let left = trackPaddingH
        let right = max(left + 1, size.width - trackPaddingH)
        let trackW = right - left
        guard trackW > 1 else { return }

        let topPad: CGFloat = compact ? 9 : 12
        let bottomPad: CGFloat = size.height - (compact ? 9 : 12)
        let waveH = max(18, bottomPad - topPad)
        let centerY = topPad + waveH / 2

        let needleTop = topPad - (compact ? 4 : 6)
        let needleBottom = bottomPad + (compact ? 4 : 6)

        // 1. Shaded landing zone in range mode
        if case let .range(low, high, minVal, maxVal, _, _, _, _, _, _) = mode {
            let fLo = fraction(Double(low), min: minVal, max: maxVal)
            let fHi = fraction(Double(high), min: minVal, max: maxVal)
            let xLo = left + fLo * trackW
            let xHi = left + fHi * trackW
            let zoneRect = CGRect(
                x: min(xLo, xHi),
                y: topPad - 3,
                width: max(2, abs(xHi - xLo)),
                height: waveH + 6
            )
            context.fill(
                Path(roundedRect: zoneRect, cornerRadius: 10),
                with: .color(MidtrackTheme.amber.opacity(0.14))
            )
        }

        // 2. 44 stylized waveform bars
        let barCount = Self.amplitudes.count
        let slotW = trackW / CGFloat(barCount)
        let barW = min(max(slotW * 0.56, 2.5), compact ? 4.2 : 5.5)

        for i in 0..<barCount {
            let barCenterF = (CGFloat(i) + 0.5) / CGFloat(barCount)
            let cx = left + barCenterF * trackW
            let amp = Self.amplitudes[i]
            let halfH = max(compact ? 2.8 : 3.5, waveH * 0.48 * amp)

            let isActive: Bool
            switch mode {
            case let .single(value, minVal, maxVal, _, _):
                let f = fraction(Double(value), min: minVal, max: maxVal)
                isActive = barCenterF >= f
            case let .range(low, high, minVal, maxVal, _, _, _, _, _, _):
                let fLo = fraction(Double(low), min: minVal, max: maxVal)
                let fHi = fraction(Double(high), min: minVal, max: maxVal)
                isActive = barCenterF >= min(fLo, fHi) && barCenterF <= max(fLo, fHi)
            }

            let barColor = isActive
                ? MidtrackTheme.primary
                : MidtrackTheme.onSurfaceVariant.opacity(0.24)
            let rect = CGRect(x: cx - barW / 2, y: centerY - halfH, width: barW, height: halfH * 2)
            context.fill(Path(roundedRect: rect, cornerRadius: barW / 2), with: .color(barColor))
        }

        // 3. Optional real-time playback cursor
        if case let .range(_, _, minVal, maxVal, _, _, playhead, _, _, _) = mode,
           let playhead {
            let pf = fraction(playhead, min: minVal, max: maxVal)
            let px = left + pf * trackW
            var linePath = Path()
            linePath.move(to: CGPoint(x: px, y: needleTop + 2))
            linePath.addLine(to: CGPoint(x: px, y: needleBottom - 2))
            context.stroke(
                linePath,
                with: .color(MidtrackTheme.onSurface.opacity(0.82)),
                style: StrokeStyle(lineWidth: 2, lineCap: .round)
            )
            let dotRect = CGRect(x: px - 3, y: needleTop - 1, width: 6, height: 6)
            context.fill(Path(ellipseIn: dotRect), with: .color(MidtrackTheme.onSurface))
        }

        // 4. Amber needle(s) & circular handle(s)
        switch mode {
        case let .single(value, minVal, maxVal, _, _):
            let nx = left + fraction(Double(value), min: minVal, max: maxVal) * trackW
            drawNeedle(
                in: &context,
                x: nx,
                top: needleTop,
                bottom: needleBottom,
                centerY: centerY,
                emphasized: activeThumb == .single || isHovering,
                label: nil
            )
        case let .range(low, high, minVal, maxVal, _, showLabels, _, _, _, _):
            let xLo = left + fraction(Double(low), min: minVal, max: maxVal) * trackW
            let xHi = left + fraction(Double(high), min: minVal, max: maxVal) * trackW
            let labelA = showLabels ? "A" : nil
            let labelB = showLabels ? "B" : nil
            if activeThumb == .low {
                drawNeedle(in: &context, x: xHi, top: needleTop, bottom: needleBottom, centerY: centerY, emphasized: false, label: labelB)
                drawNeedle(in: &context, x: xLo, top: needleTop, bottom: needleBottom, centerY: centerY, emphasized: true, label: labelA)
            } else {
                drawNeedle(in: &context, x: xLo, top: needleTop, bottom: needleBottom, centerY: centerY, emphasized: false, label: labelA)
                drawNeedle(in: &context, x: xHi, top: needleTop, bottom: needleBottom, centerY: centerY, emphasized: activeThumb == .high, label: labelB)
            }
        }
    }

    private func drawNeedle(
        in context: inout GraphicsContext,
        x: CGFloat,
        top: CGFloat,
        bottom: CGFloat,
        centerY: CGFloat,
        emphasized: Bool,
        label: String?
    ) {
        var line = Path()
        line.move(to: CGPoint(x: x, y: top))
        line.addLine(to: CGPoint(x: x, y: bottom))

        // Soft outer glow
        context.stroke(
            line,
            with: .color(MidtrackTheme.amber.opacity(0.22)),
            style: StrokeStyle(lineWidth: compact ? 8 : 11, lineCap: .round)
        )
        // Crisp amber needle
        context.stroke(
            line,
            with: .color(MidtrackTheme.amber),
            style: StrokeStyle(lineWidth: compact ? 2.2 : 2.6, lineCap: .round)
        )

        let baseR: CGFloat = label != nil ? (compact ? 9.5 : 11.5) : (compact ? 7.5 : 9.5)
        let r = emphasized ? baseR + 1.5 : baseR
        let circleRect = CGRect(x: x - r, y: centerY - r, width: r * 2, height: r * 2)
        context.fill(Path(ellipseIn: circleRect), with: .color(MidtrackTheme.amber))
        context.stroke(Path(ellipseIn: circleRect), with: .color(MidtrackTheme.card), lineWidth: 2.2)

        if let label {
            let text = Text(label)
                .font(.system(size: compact ? 9.5 : 10.5, weight: .bold))
                .foregroundStyle(MidtrackTheme.onAmber)
            context.draw(context.resolve(text), at: CGPoint(x: x, y: centerY), anchor: .center)
        }
    }

    // MARK: - Pointer Gesture Handling

    private func handleDragChanged(x: CGFloat, width: CGFloat) {
        let left = trackPaddingH
        let right = max(left + 1, width - trackPaddingH)
        let f = min(max((x - left) / (right - left), 0), 1)

        switch mode {
        case let .single(current, minVal, maxVal, step, onChange):
            activeThumb = .single
            let next = steppedValue(fraction: f, min: minVal, max: maxVal, step: step)
            if next != current {
                onChange(next)
            }

        case let .range(low, high, minVal, maxVal, minGap, _, _, onChange, onThumbDrag, _):
            if activeThumb == .none {
                let xLo = left + fraction(Double(low), min: minVal, max: maxVal) * (right - left)
                let xHi = left + fraction(Double(high), min: minVal, max: maxVal) * (right - left)
                let dLo = abs(x - xLo)
                let dHi = abs(x - xHi)
                if abs(dLo - dHi) < 6 {
                    activeThumb = x >= (xLo + xHi) / 2 ? .high : .low
                } else {
                    activeThumb = dLo < dHi ? .low : .high
                }
            }
            let raw = steppedValue(fraction: f, min: minVal, max: maxVal, step: 1)
            let gap = max(1, minGap)
            if activeThumb == .low {
                let maxAllowed = max(minVal, high - gap)
                let nextLow = min(max(raw, minVal), maxAllowed)
                if nextLow != low {
                    onChange(nextLow, high)
                    onThumbDrag?(false, nextLow)
                }
            } else if activeThumb == .high {
                let minAllowed = min(maxVal, low + gap)
                let nextHigh = min(max(raw, minAllowed), maxVal)
                if nextHigh != high {
                    onChange(low, nextHigh)
                    onThumbDrag?(true, nextHigh)
                }
            }
        }
    }

    private func handleDragEnded(x: CGFloat, width: CGFloat) {
        let released = activeThumb
        handleDragChanged(x: x, width: width)
        activeThumb = .none

        if case let .range(low, high, _, _, _, _, _, _, _, onThumbRelease) = mode {
            switch released {
            case .low:
                onThumbRelease?(false, low)
            case .high:
                onThumbRelease?(true, high)
            default:
                break
            }
        }
    }

    // MARK: - Math & Accessibility

    private func fraction(_ value: Double, min minVal: Int, max maxVal: Int) -> CGFloat {
        let span = max(1, maxVal - minVal)
        return CGFloat(min(max((value - Double(minVal)) / Double(span), 0), 1))
    }

    private func steppedValue(fraction f: CGFloat, min minVal: Int, max maxVal: Int, step: Int) -> Int {
        let safeStep = max(1, step)
        let raw = Double(minVal) + Double(f) * Double(max(1, maxVal - minVal))
        let stepped = Int(((raw - Double(minVal)) / Double(safeStep)).rounded()) * safeStep + minVal
        return Swift.min(Swift.max(stepped, minVal), maxVal)
    }

    private var accessibilityLabel: String {
        switch mode {
        case .single:
            return "Waveform jump target scrubber"
        case let .range(_, _, _, _, _, showLabels, _, _, _, _):
            return showLabels ? "A-B loop range waveform scrubber" : "Random window waveform scrubber"
        }
    }

    private var accessibilityValue: String {
        switch mode {
        case let .single(value, _, _, _, _):
            return "\(value)"
        case let .range(low, high, _, _, _, _, _, _, _, _):
            return "\(low) to \(high)"
        }
    }

    private func handleAccessibilityAdjustment(direction: AccessibilityAdjustmentDirection) {
        let delta = direction == .increment ? 1 : -1
        switch mode {
        case let .single(value, minVal, maxVal, step, onChange):
            let next = Swift.min(Swift.max(value + delta * max(1, step), minVal), maxVal)
            onChange(next)
        case let .range(low, high, _, maxVal, minGap, _, _, onChange, _, _):
            let nextHigh = Swift.min(Swift.max(high + delta, low + max(1, minGap)), maxVal)
            onChange(low, nextHigh)
        }
    }
}
