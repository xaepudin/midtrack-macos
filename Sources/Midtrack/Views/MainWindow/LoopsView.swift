import MidtrackKit
import SwiftUI

/// Per-app, per-track A-B Loops workspace modeled after `song-seeker`'s Loops tab:
/// - Independent A-B loops master toggle (works even when Auto-jump is paused)
/// - Live search, `Enabled only` chip, and per-app filter chips
/// - Grouped rule cards by app when viewing All apps, with active looping highlight
struct LoopsView: View {
    @Bindable var model: AppModel
    var nowPlaying: NowPlayingState

    @State private var searchQuery = ""
    @State private var selectedAppFilter: String? = nil
    @State private var enabledOnly = false

    private var appCounts: [(player: String, count: Int)] {
        var counts: [String: Int] = [:]
        for rule in model.loopRules {
            counts[rule.player, default: 0] += 1
        }
        return counts
            .map { (player: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.player.localizedCaseInsensitiveCompare(rhs.player) == .orderedAscending
            }
    }

    private var filteredRules: [LoopRule] {
        let needle = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.loopRules.filter { rule in
            if enabledOnly && !rule.enabled { return false }
            if let appFilter = selectedAppFilter, rule.player != appFilter { return false }
            if !needle.isEmpty {
                let matchesTitle = rule.titleQuery.lowercased().contains(needle)
                let matchesApp = rule.player.lowercased().contains(needle)
                if !matchesTitle && !matchesApp { return false }
            }
            return true
        }
    }

    private var groupedRules: [(player: String, rules: [LoopRule])] {
        let grouped = Dictionary(grouping: filteredRules, by: \.player)
        let activeId = nowPlaying.activeLoopRuleId
        return grouped
            .map { (player: $0.key, rules: $0.value) }
            .sorted { lhs, rhs in
                let lhsActive = activeId != nil && lhs.rules.contains(where: { $0.id == activeId })
                let rhsActive = activeId != nil && rhs.rules.contains(where: { $0.id == activeId })
                if lhsActive != rhsActive { return lhsActive }
                return lhs.player.localizedCaseInsensitiveCompare(rhs.player) == .orderedAscending
            }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerRow
                pausedBanner
                masterSwitchCard

                if model.loopRules.isEmpty {
                    emptyStateCard
                } else {
                    filterBar
                    if filteredRules.isEmpty {
                        filteredEmptyState
                    } else {
                        rulesContent
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 660, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .onChange(of: model.loopRules) { _, rules in
            if let filter = selectedAppFilter, !rules.contains(where: { $0.player == filter }) {
                selectedAppFilter = nil
            }
        }
    }

    // MARK: - Header & Status

    private var headerRow: some View {
        HStack(spacing: 10) {
            Text("A-B Loops")
                .font(.title2.weight(.bold))
                .foregroundStyle(MidtrackTheme.onSurface)

            headerBadge

            Spacer(minLength: 8)

            Button {
                model.openNewLoopEditor(prefillPlayer: selectedAppFilter)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                    Text("Add loop")
                        .font(.callout.weight(.semibold))
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 6.5)
                .foregroundStyle(MidtrackTheme.onPrimaryContainer)
                .background(Capsule().fill(MidtrackTheme.primaryContainer))
            }
            .buttonStyle(.plain)
            .help("Create a new A-B loop rule (⌘L)")
        }
    }

    private var headerBadge: some View {
        let count = model.enabledLoopCount
        let showPaused = !model.effectiveLoopsEnabled && count > 0
        let text: String
        if showPaused {
            text = "Paused"
        } else if count == 0 {
            text = "No rules"
        } else if count == 1 {
            text = "1 enabled"
        } else {
            text = "\(count) enabled"
        }

        let fg: Color = showPaused
            ? MidtrackTheme.statusWarning
            : (count > 0 ? MidtrackTheme.onPrimaryContainer : MidtrackTheme.onSurfaceVariant)
        let bg: Color = showPaused
            ? MidtrackTheme.statusWarningContainer
            : (count > 0 ? MidtrackTheme.primaryContainer : MidtrackTheme.surfaceHigh)

        return StudioBadgePill(text: text, foreground: fg, background: bg)
    }

    @ViewBuilder
    private var pausedBanner: some View {
        if model.masterPaused {
            HStack(spacing: 12) {
                Image(systemName: "pause.circle.fill")
                    .foregroundStyle(MidtrackTheme.statusWarning)
                    .font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Midtrack is paused")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(MidtrackTheme.onSurface)
                    Text("Resume Midtrack so Auto-jump and A-B loops run automatically.")
                        .font(.caption)
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                }
                Spacer(minLength: 8)
                Button("Resume") {
                    model.masterPaused = false
                }
                .buttonStyle(.borderedProminent)
                .tint(MidtrackTheme.primary)
                .controlSize(.small)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(MidtrackTheme.statusWarningContainer)
                    .strokeBorder(MidtrackTheme.statusWarning.opacity(0.35), lineWidth: 1)
            )
        }
    }

    private var masterSwitchCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("A-B loops")
                    .font(.headline)
                    .foregroundStyle(MidtrackTheme.onSurface)
                Text(model.loopsMasterSubtitle)
                    .font(.caption)
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant)
            }
            Spacer(minLength: 8)
            Toggle("Enable A-B loops", isOn: $model.loopsEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(MidtrackTheme.primary)
                .help("Toggle A-B loop monitoring independently of Auto-jump (⇧⌘L)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .midtrackCard(padding: 15)
    }

    // MARK: - Search & Filter Chips

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                    .font(.system(size: 13))
                TextField("Search tracks or apps", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.callout)
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().fill(MidtrackTheme.surfaceHigh))
            .overlay(Capsule().strokeBorder(MidtrackTheme.outlineVariant.opacity(0.7), lineWidth: 1))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    StudioChipButton(
                        label: "Enabled only",
                        isSelected: enabledOnly,
                        systemImage: enabledOnly ? "checkmark" : nil
                    ) {
                        enabledOnly.toggle()
                    }

                    Divider()
                        .frame(height: 16)
                        .padding(.horizontal, 2)

                    StudioChipButton(
                        label: "All apps",
                        isSelected: selectedAppFilter == nil
                    ) {
                        selectedAppFilter = nil
                    }

                    ForEach(appCounts, id: \.player) { item in
                        StudioChipButton(
                            label: "\(item.player) (\(item.count))",
                            isSelected: selectedAppFilter == item.player
                        ) {
                            selectedAppFilter = item.player
                        }
                    }
                }
            }
        }
    }

    // MARK: - Rules List & Empty States

    private var rulesContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if selectedAppFilter == nil {
                ForEach(groupedRules, id: \.player) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 7) {
                            PlayerIconView(playerName: group.player, size: 18)
                            Text(group.player)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                            Text("\(group.rules.count)")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                                .background(Capsule().fill(MidtrackTheme.surfaceHigh))
                            Spacer()
                        }
                        .padding(.horizontal, 4)
                        .padding(.top, 4)

                        ForEach(group.rules) { rule in
                            LoopRuleRowView(
                                model: model,
                                rule: rule,
                                isActiveNow: nowPlaying.activeLoopRuleId == rule.id
                            )
                        }
                    }
                }
            } else {
                ForEach(filteredRules) { rule in
                    LoopRuleRowView(
                        model: model,
                        rule: rule,
                        isActiveNow: nowPlaying.activeLoopRuleId == rule.id
                    )
                }
            }
        }
    }

    private var emptyStateCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "repeat")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(MidtrackTheme.primary)
                .frame(width: 56, height: 56)
                .background(
                    Circle().fill(MidtrackTheme.primaryContainer.opacity(0.6))
                )

            Text("No A-B loop rules yet")
                .font(.headline)
                .foregroundStyle(MidtrackTheme.onSurface)

            Text("Repeat a favorite section on a specific app and track — for example, YouTube Music · “Nights Like This” · 0:45–1:32.\n\nLoop rules always run when Midtrack is active, even if the app is excluded from Auto-jump.")
                .font(.callout)
                .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

            HStack(spacing: 10) {
                if nowPlaying.hasTrack {
                    Button {
                        model.openLoopEditorForCurrentTrack()
                    } label: {
                        Label("Loop “\(nowPlaying.title)”", systemImage: "repeat")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(MidtrackTheme.primary)
                }
                Button {
                    model.openNewLoopEditor()
                } label: {
                    Label("Add Loop Rule", systemImage: "plus")
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .midtrackCard(padding: 0)
    }

    private var filteredEmptyState: some View {
        VStack(spacing: 10) {
            Text("No loop rules match your current filter.")
                .font(.callout)
                .foregroundStyle(MidtrackTheme.onSurfaceVariant)
            Button("Clear filters") {
                searchQuery = ""
                selectedAppFilter = nil
                enabledOnly = false
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
}

private struct LoopRuleRowView: View {
    var model: AppModel
    let rule: LoopRule
    let isActiveNow: Bool

    @State private var isHovering = false
    @State private var confirmDelete = false

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { rule.enabled },
            set: { model.setLoopRuleEnabled(id: rule.id, enabled: $0) }
        )
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                PlayerIconView(playerName: rule.player, size: 34)
                if isActiveNow {
                    Circle()
                        .fill(MidtrackTheme.statusOn)
                        .overlay(Circle().strokeBorder(MidtrackTheme.card, lineWidth: 1.5))
                        .frame(width: 10, height: 10)
                        .offset(x: 2, y: 2)
                }
            }
            .opacity(rule.enabled ? 1 : 0.5)

            VStack(alignment: .leading, spacing: 4) {
                Text(rule.titleQuery)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(MidtrackTheme.onSurface)
                    .lineLimit(1)
                    .truncationMode(.tail)

                HStack(spacing: 8) {
                    Text(rule.rangeLabel)
                        .font(.caption.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .foregroundStyle(isActiveNow ? MidtrackTheme.onAmberContainer : MidtrackTheme.onSurface)
                        .background(
                            Capsule().fill(isActiveNow ? MidtrackTheme.amberContainer : MidtrackTheme.surfaceHigh)
                        )

                    Text(metaText)
                        .font(.caption)
                        .foregroundStyle(isActiveNow ? MidtrackTheme.amber : MidtrackTheme.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .opacity(rule.enabled ? 1 : 0.55)

            Spacer(minLength: 8)

            Toggle("Enable loop for \(rule.titleQuery)", isOn: enabledBinding)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(MidtrackTheme.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isHovering ? MidtrackTheme.surfaceHigh.opacity(0.65) : MidtrackTheme.card)
                .strokeBorder(
                    isActiveNow ? MidtrackTheme.amber.opacity(0.55) : MidtrackTheme.outlineVariant.opacity(0.7),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture {
            model.openLoopEditor(ruleId: rule.id)
        }
        .contextMenu {
            Button("Edit Loop…") {
                model.openLoopEditor(ruleId: rule.id)
            }
            Button(rule.enabled ? "Disable Rule" : "Enable Rule") {
                model.setLoopRuleEnabled(id: rule.id, enabled: !rule.enabled)
            }
            Button("Duplicate") {
                model.duplicateLoopRule(rule)
            }
            Divider()
            Button("Delete", role: .destructive) {
                confirmDelete = true
            }
        }
        .confirmationDialog(
            "Delete loop rule?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                model.deleteLoopRule(id: rule.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Remove A-B loop for “\(rule.titleQuery)”?")
        }
    }

    private var metaText: String {
        var parts: [String] = []
        if isActiveNow { parts.append("Looping") }
        parts.append(rule.player)
        parts.append(rule.matchMode.title)
        return parts.joined(separator: " · ")
    }
}
