import MidtrackKit
import SwiftUI

/// Live chronological feed of recent jumps, A-B loops, restarts, baselines, and skips.
struct ActivityView: View {
    @Bindable var model: AppModel
    @State private var filter: ActivityFilter = .all

    private enum ActivityFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case jumped = "Jumped"
        case loops = "Loops"
        case skipped = "Skipped"

        var id: String { rawValue }
    }

    private var filteredEntries: [ActivityEntry] {
        switch filter {
        case .all:
            return model.activity
        case .jumped:
            return model.activity.filter { $0.kind == .jumped || $0.kind == .restarted }
        case .loops:
            return model.activity.filter { $0.kind == .looped }
        case .skipped:
            return model.activity.filter { $0.kind == .skipped || $0.kind == .ignored }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerBar

                if filteredEntries.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(MidtrackTheme.primary)
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(MidtrackTheme.primaryContainer.opacity(0.6)))
                        Text(model.activity.isEmpty ? "No Activity Yet" : "No Matching Events")
                            .font(.headline)
                            .foregroundStyle(MidtrackTheme.onSurface)
                        Text(model.activity.isEmpty
                             ? "Skip to a new song in your music player to see jumps, A-B loops, and plain-English skip reasons here."
                             : "Switch filters to see other events from this session.")
                            .font(.callout)
                            .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 420)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                    .padding(.horizontal, 20)
                    .midtrackCard(padding: 0)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 {
                                Divider()
                                    .overlay(MidtrackTheme.outlineVariant.opacity(0.6))
                                    .padding(.leading, 48)
                            }
                            ActivityRow(entry: entry)
                        }
                    }
                    .midtrackCard(padding: 6)
                }
            }
            .padding(20)
            .frame(maxWidth: 660, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            StudioSegmentedPicker(
                options: ActivityFilter.allCases,
                selection: $filter,
                title: { $0.rawValue },
                compact: true
            )
            .frame(maxWidth: 320)

            Spacer(minLength: 8)

            Button("Clear") {
                model.clearActivity()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(model.activity.isEmpty)
        }
    }
}

private struct ActivityRow: View {
    let entry: ActivityEntry

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: iconName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(iconTint)
                .frame(width: 28, height: 28)
                .background(iconTint.opacity(0.15), in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(MidtrackTheme.onSurface)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let subtitle = subtitleText {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(entry.detail)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(detailColor)
                    .lineLimit(1)
                Text(entry.date, format: .dateTime.hour().minute().second())
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant.opacity(0.75))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var subtitleText: String? {
        let parts = [entry.artist, entry.player].compactMap { value -> String? in
            guard let value, !value.isEmpty, value != entry.title else { return nil }
            return value
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var iconName: String {
        switch entry.kind {
        case .jumped: return "forward.end.fill"
        case .looped: return "repeat"
        case .restarted: return "arrow.counterclockwise"
        case .skipped: return "exclamationmark.triangle.fill"
        case .baseline: return "flag.fill"
        case .ignored: return "slash.circle.fill"
        }
    }

    private var iconTint: Color {
        switch entry.kind {
        case .jumped: return MidtrackTheme.statusOn
        case .looped: return MidtrackTheme.amber
        case .restarted: return MidtrackTheme.primary
        case .skipped: return MidtrackTheme.statusWarning
        case .baseline: return MidtrackTheme.primary
        case .ignored: return MidtrackTheme.statusWarning
        }
    }

    private var detailColor: Color {
        switch entry.kind {
        case .looped: return MidtrackTheme.amber
        case .jumped, .restarted: return MidtrackTheme.onSurface
        default: return MidtrackTheme.onSurfaceVariant
        }
    }
}
