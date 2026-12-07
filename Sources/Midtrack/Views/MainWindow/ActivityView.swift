import MidtrackKit
import SwiftUI

/// Live chronological feed of recent jumps, skips, baselines, and ignored sessions.
struct ActivityView: View {
    @Bindable var model: AppModel
    @State private var filter: ActivityFilter = .all

    private enum ActivityFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case jumped = "Jumped"
        case skipped = "Skipped"

        var id: String { rawValue }
    }

    private var filteredEntries: [ActivityEntry] {
        switch filter {
        case .all:
            return model.activity
        case .jumped:
            return model.activity.filter { $0.kind == .jumped }
        case .skipped:
            return model.activity.filter { $0.kind == .skipped || $0.kind == .ignored }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerBar

                if filteredEntries.isEmpty {
                    ContentUnavailableView(
                        model.activity.isEmpty ? "No Activity Yet" : "No Matching Events",
                        systemImage: "clock",
                        description: Text(model.activity.isEmpty
                                          ? "Track changes, automatic jumps, and skip reasons appear here as you listen."
                                          : "Switch filters to see other events from this session.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 280)
                    .midtrackCard(padding: 16)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, 44)
                            }
                            ActivityRow(entry: entry)
                        }
                    }
                    .midtrackCard(padding: 6)
                }
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Picker("Filter", selection: $filter) {
                ForEach(ActivityFilter.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 220)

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
                .frame(width: 26, height: 26)
                .background(iconTint.opacity(0.14), in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.tail)

                HStack(spacing: 6) {
                    if let subtitle = subtitleText {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(entry.detail)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(entry.kind == .jumped ? .primary : .secondary)
                    .lineLimit(1)
                Text(entry.date, format: .dateTime.hour().minute().second())
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
        case .skipped: return "arrow.uturn.right"
        case .baseline: return "flag.fill"
        case .ignored: return "slash.circle.fill"
        }
    }

    private var iconTint: Color {
        switch entry.kind {
        case .jumped: return .orange
        case .skipped: return .secondary
        case .baseline: return .accentColor
        case .ignored: return .orange
        }
    }
}
