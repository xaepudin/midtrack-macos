import MidtrackKit
import SwiftUI

/// Shared Jump Target editor: segmented mode switcher, active slider/range control,
/// and one-click presets. Used in both the menu bar popover and Overview.
struct JumpRuleEditor: View {
    @Bindable var model: AppModel
    var compact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 14) {
            Picker("Jump Mode", selection: $model.settings.mode) {
                ForEach(Prefs.Mode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .accessibilityLabel("Jump mode")

            switch model.settings.mode {
            case .absolute:
                timeControls
            case .relative:
                percentControls
            case .random:
                randomControls
            }
        }
    }

    private var timeControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Fixed offset")
                    .font(compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(SeekLogic.format(Double(model.settings.absoluteSeconds)))
                    .font((compact ? Font.callout : Font.body).weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)
            }

            Slider(
                value: $model.absoluteSecondsDouble,
                in: 5...max(600, Double(model.settings.absoluteSeconds))
            )
            .accessibilityLabel("Fixed offset in seconds")
            .accessibilityValue(SeekLogic.format(Double(model.settings.absoluteSeconds)))
            .help("Jump every new track to this fixed timestamp.")

            presetBar {
                ForEach(SeekPresets.time) { preset in
                    PresetChip(
                        label: preset.label,
                        isSelected: model.settings.absoluteSeconds == preset.seconds
                    ) {
                        model.settings.absoluteSeconds = preset.seconds
                    }
                }
            }
        }
    }

    private var percentControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Track position")
                    .font(compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(model.settings.relativePercent)%")
                    .font((compact ? Font.callout : Font.body).weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)
            }

            Slider(
                value: $model.relativePercentDouble,
                in: 1...99
            )
            .accessibilityLabel("Percent into the track")
            .accessibilityValue("\(model.settings.relativePercent) percent")
            .help("Jump to the same fraction of every track.")

            presetBar {
                ForEach(SeekPresets.percent) { preset in
                    PresetChip(
                        label: preset.label,
                        isSelected: model.settings.relativePercent == preset.percent
                    ) {
                        model.settings.relativePercent = preset.percent
                    }
                }
            }
        }
    }

    private var randomControls: some View {
        let window = model.settings.window

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Random window")
                    .font(compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(window.lowerBound)% – \(window.upperBound)%")
                    .font((compact ? Font.callout : Font.body).weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)
            }

            PercentRangeSlider(
                start: $model.settings.randomMin,
                end: $model.settings.randomMax,
                tint: .orange
            )

            presetBar {
                ForEach(SeekPresets.random) { preset in
                    PresetChip(
                        label: preset.label,
                        isSelected: window.lowerBound == preset.minPercent && window.upperBound == preset.maxPercent
                    ) {
                        model.settings.randomMin = preset.minPercent
                        model.settings.randomMax = preset.maxPercent
                    }
                }
            }
        }
    }

    private func presetBar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 6) {
            if !compact {
                Text("Presets")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, 2)
            }
            content()
            Spacer(minLength: 0)
        }
    }
}

private struct PresetChip: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(isSelected ? .semibold : .regular).monospacedDigit())
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                .background(
                    Capsule()
                        .fill(isSelected
                              ? Color.accentColor.opacity(0.18)
                              : Color.primary.opacity(isHovering ? 0.09 : 0.05))
                        .strokeBorder(
                            isSelected ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                            lineWidth: 1
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
