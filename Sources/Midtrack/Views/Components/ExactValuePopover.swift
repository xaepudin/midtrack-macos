import MidtrackKit
import SwiftUI

/// Native macOS popover opened when clicking the hero readout (`1:00`, `20%`, `15–60%`)
/// to enter an exact numeric or `m:ss` value directly.
struct ExactValuePopover: View {
    let mode: Prefs.Mode
    let absoluteSeconds: Int
    let relativePercent: Int
    let randomMin: Int
    let randomMax: Int
    let onApplyTime: (Int) -> Void
    let onApplyPercent: (Int) -> Void
    let onApplyRandom: (Int, Int) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var primaryText = ""
    @State private var secondaryText = ""
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(titleText)
                .font(.headline)

            switch mode {
            case .absolute:
                VStack(alignment: .leading, spacing: 4) {
                    TextField("e.g. 90 or 1:30", text: $primaryText)
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospacedDigit())
                        .onSubmit { apply() }
                    Text("Enter seconds (e.g. 90) or timestamp (e.g. 1:30).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

            case .relative:
                HStack(spacing: 6) {
                    TextField("1–99", text: $primaryText)
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospacedDigit())
                        .onSubmit { apply() }
                    Text("%")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

            case .random:
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Min %")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        TextField("15", text: $primaryText)
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospacedDigit())
                            .onSubmit { apply() }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Max %")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        TextField("60", text: $secondaryText)
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospacedDigit())
                            .onSubmit { apply() }
                    }
                }
            }

            if let errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(MidtrackTheme.error)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Apply") { apply() }
                    .buttonStyle(.borderedProminent)
                    .tint(MidtrackTheme.primary)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 260)
        .onAppear {
            switch mode {
            case .absolute:
                primaryText = LoopRules.formatTimestamp(Double(absoluteSeconds))
            case .relative:
                primaryText = "\(relativePercent)"
            case .random:
                primaryText = "\(min(randomMin, randomMax))"
                secondaryText = "\(max(randomMin, randomMax))"
            }
        }
    }

    private var titleText: String {
        switch mode {
        case .absolute: return "Jump Time"
        case .relative: return "Jump Percent"
        case .random: return "Random Range (%)"
        }
    }

    private func apply() {
        switch mode {
        case .absolute:
            guard let parsed = LoopRules.parseTimestamp(primaryText) else {
                errorText = "Enter seconds (e.g. 90) or m:ss (e.g. 1:30)."
                return
            }
            let clamped = min(max(Int(parsed.rounded()), 1), 7200)
            onApplyTime(clamped)
            dismiss()

        case .relative:
            guard let pct = Int(primaryText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                errorText = "Enter a number between 1 and 99."
                return
            }
            onApplyPercent(min(max(pct, 1), 99))
            dismiss()

        case .random:
            guard let lo = Int(primaryText.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let hi = Int(secondaryText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                errorText = "Enter valid percentages between 1 and 99."
                return
            }
            let clampedLo = min(max(min(lo, hi), 1), 98)
            let clampedHi = min(max(max(lo, hi), clampedLo + 1), 99)
            onApplyRandom(clampedLo, clampedHi)
            dismiss()
        }
    }
}
