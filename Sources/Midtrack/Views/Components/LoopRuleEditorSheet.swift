import AppKit
import MidtrackKit
import SwiftUI
import UniformTypeIdentifiers

/// Modal sheet for creating or editing a per-app, per-track A-B loop rule,
/// ported from `song-seeker`'s `LoopRuleBottomSheet`:
/// - App picker (detected/running apps + Browse `/Applications`)
/// - Track title + 1-click "Use playing" + Live match feedback
/// - Contains / Exact title match switcher
/// - Real-time A-B WaveformScrubberView with live playhead & Live seek auditioning
/// - Start (A) & End (B) timestamp fields + live `Now (m:ss)` capture chips
/// - Span preview, track-end clamp note, validation, and Delete confirmation
struct LoopRuleEditorSheet: View {
    var model: AppModel
    var nowPlaying: NowPlayingState
    let context: LoopEditorContext

    @Environment(\.dismiss) private var dismiss

    @State private var editingRuleId: String?
    @State private var editingCreatedAt: Date = Date()
    @State private var selectedPlayer: String = ""
    @State private var titleQuery: String = ""
    @State private var matchMode: TitleMatchMode = .contains
    @State private var startText: String = "0:00"
    @State private var endText: String = "0:30"
    @State private var ruleEnabled: Bool = true
    @State private var liveSeekEnabled: Bool = true
    @State private var prefillDuration: Double = 0

    @State private var errorMessage: String?
    @State private var confirmDelete = false
    @State private var lastLiveSeekAt: Date = .distantPast
    @State private var lastLiveSeekSec: Int = -1

    private static let defaultOfflineMaxSec = 300
    private static let liveSeekThrottleSeconds: TimeInterval = 0.18

    var body: some View {
        VStack(spacing: 0) {
            // Sheet Header
            HStack {
                Text(editingRuleId == nil ? "New A-B loop" : "Edit A-B loop")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(MidtrackTheme.onSurface)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            Divider().overlay(MidtrackTheme.outlineVariant)

            // Live-ticking editor body
            TimelineView(.periodic(from: .now, by: 0.18)) { timeline in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        appPickerSection
                        trackTitleSection
                        matchModeSection
                        waveformSeekerSection(now: timeline.date)
                        timestampsSection(now: timeline.date)
                        previewAndErrorSection
                        Divider().overlay(MidtrackTheme.outlineVariant)
                        enabledSwitchRow
                    }
                    .padding(20)
                }
            }

            Divider().overlay(MidtrackTheme.outlineVariant)

            // Footer Actions
            HStack(spacing: 10) {
                if editingRuleId != nil {
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(MidtrackTheme.error)
                }

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Save") {
                    saveRule()
                }
                .buttonStyle(.borderedProminent)
                .tint(MidtrackTheme.primary)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(width: 500, height: 670)
        .background(MidtrackTheme.canvas)
        .onAppear {
            loadContext()
            model.isAuditioningLoop = true
        }
        .onDisappear {
            model.isAuditioningLoop = false
        }
        .confirmationDialog(
            "Delete loop rule?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let id = editingRuleId {
                    model.deleteLoopRule(id: id)
                }
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let label = titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            Text("Remove A-B loop for “\(label.isEmpty ? "this track" : label)”?")
        }
    }

    // MARK: - App Picker

    private var appPickerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("App")
                .font(.caption.weight(.bold))
                .foregroundStyle(MidtrackTheme.onSurfaceVariant)

            Menu {
                let candidates = model.availableAppNamesForPicker()
                if !candidates.isEmpty {
                    ForEach(candidates, id: \.self) { appName in
                        Button {
                            selectedPlayer = appName
                            errorMessage = nil
                        } label: {
                            let playingSuffix = (nowPlaying.hasTrack && nowPlaying.app == appName) ? " · Playing" : ""
                            Text("\(appName)\(playingSuffix)")
                        }
                    }
                    Divider()
                }
                Button("Choose Other App…") {
                    pickApplicationFromFinder()
                }
            } label: {
                HStack(spacing: 10) {
                    if selectedPlayer.isEmpty {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(MidtrackTheme.primary)
                            .frame(width: 28, height: 28)
                            .background(MidtrackTheme.primaryContainer.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
                    } else {
                        PlayerIconView(playerName: selectedPlayer, size: 28)
                    }

                    Text(selectedPlayer.isEmpty ? "Choose an app…" : selectedPlayer)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(selectedPlayer.isEmpty ? MidtrackTheme.onSurfaceVariant : MidtrackTheme.onSurface)
                        .lineLimit(1)

                    Spacer()

                    Text("Change")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(MidtrackTheme.primary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(MidtrackTheme.surfaceHigh)
                        .strokeBorder(MidtrackTheme.outlineVariant.opacity(0.75), lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
        }
    }

    // MARK: - Track Title & Live Match

    private var trackTitleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Track title")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant)

                Spacer()

                if shouldShowUsePlayingChip {
                    StudioChipButton(label: "Use playing", isSelected: false, systemImage: "music.note") {
                        if selectedPlayer.isEmpty && !nowPlaying.app.isEmpty {
                            selectedPlayer = nowPlaying.app
                        }
                        titleQuery = nowPlaying.title
                        errorMessage = nil
                    }
                }
            }

            TextField("e.g. Nights Like This", text: $titleQuery)
                .textFieldStyle(.roundedBorder)
                .font(.body)
                .onChange(of: titleQuery) { _, _ in errorMessage = nil }

            if let matchesLive = liveMatchResult {
                HStack(spacing: 5) {
                    Image(systemName: matchesLive ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(matchesLive ? MidtrackTheme.statusOn : MidtrackTheme.onSurfaceVariant)
                    Text(matchesLive
                         ? "Matches currently playing track"
                         : "Does not match currently playing track (“\(nowPlaying.title)”)")
                        .font(.caption)
                        .foregroundStyle(matchesLive ? MidtrackTheme.statusOn : MidtrackTheme.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
    }

    // MARK: - Match Mode

    private var matchModeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Title matching")
                .font(.caption.weight(.bold))
                .foregroundStyle(MidtrackTheme.onSurfaceVariant)

            StudioSegmentedPicker(
                options: TitleMatchMode.allCases,
                selection: $matchMode,
                title: { $0.title },
                compact: true
            )

            Text(matchMode.hint)
                .font(.caption)
                .foregroundStyle(MidtrackTheme.onSurfaceVariant)
        }
    }

    // MARK: - Real-Time A-B Waveform Seeker

    private func waveformSeekerSection(now: Date) -> some View {
        let startSec = parsedStartSeconds.map { max(0, Int($0.rounded())) } ?? 0
        let endSec = parsedEndSeconds.map { max(startSec + 1, Int($0.rounded())) } ?? max(startSec + 30, 30)
        let maxSec = scrubberMaxSeconds(endSec: endSec)
        let clampedStart = min(max(startSec, 0), max(0, maxSec - 1))
        let clampedEnd = min(max(endSec, clampedStart + 1), maxSec)

        let allowLive = isLiveSessionMatchingInput
        let livePos = allowLive ? nowPlaying.estimatedElapsed(at: now) : nil

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(parsedStartSeconds.map(LoopRules.formatTimestamp) ?? "--:--") – \(parsedEndSeconds.map(LoopRules.formatTimestamp) ?? "--:--")")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(MidtrackTheme.onSurface)

                Spacer()

                if allowLive {
                    StudioChipButton(
                        label: "Live seek",
                        isSelected: liveSeekEnabled,
                        systemImage: liveSeekEnabled ? "waveform.path" : nil,
                        tint: MidtrackTheme.primary
                    ) {
                        liveSeekEnabled.toggle()
                    }
                    .help("Immediately seek the playing track as you drag handles A or B")
                }
            }

            WaveformScrubberView(
                mode: .range(
                    low: clampedStart,
                    high: clampedEnd,
                    min: 0,
                    max: maxSec,
                    minGap: 1,
                    showLabels: true,
                    playhead: livePos,
                    onChange: { newLo, newHi in
                        startText = LoopRules.formatTimestamp(Double(newLo))
                        endText = LoopRules.formatTimestamp(Double(newHi))
                        errorMessage = nil
                    },
                    onThumbDrag: { _, sec in
                        maybeSendLiveSeek(sec: sec, force: false)
                    },
                    onThumbRelease: { _, sec in
                        maybeSendLiveSeek(sec: sec, force: true)
                    }
                ),
                compact: false
            )

            HStack {
                Text("0:00")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant)

                Spacer()

                if let livePos {
                    Text("\(nowPlaying.isPlaying ? "▶" : "❚❚") \(LoopRules.formatTimestamp(livePos))")
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(MidtrackTheme.primary)
                }

                Spacer()

                Text(LoopRules.formatTimestamp(Double(maxSec)))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant)
            }
            .padding(.horizontal, 6)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(MidtrackTheme.surfaceHigh)
                .strokeBorder(MidtrackTheme.outlineVariant.opacity(0.65), lineWidth: 1)
        )
    }

    // MARK: - Start (A) & End (B) Inputs

    private func timestampsSection(now: Date) -> some View {
        let livePos = isLiveSessionMatchingInput ? nowPlaying.estimatedElapsed(at: now) : nil

        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Start (A)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                TextField("m:ss", text: $startText)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospacedDigit())
                    .onChange(of: startText) { _, _ in errorMessage = nil }

                if let livePos {
                    StudioChipButton(
                        label: "Now (\(LoopRules.formatTimestamp(livePos)))",
                        isSelected: false
                    ) {
                        startText = LoopRules.formatTimestamp(livePos)
                        errorMessage = nil
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("End (B)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant)
                TextField("m:ss", text: $endText)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospacedDigit())
                    .onChange(of: endText) { _, _ in errorMessage = nil }

                if let livePos {
                    StudioChipButton(
                        label: "Now (\(LoopRules.formatTimestamp(livePos)))",
                        isSelected: false
                    ) {
                        endText = LoopRules.formatTimestamp(livePos)
                        errorMessage = nil
                    }
                }
            }
        }
    }

    // MARK: - Span Preview, Clamp Note & Validation Error

    @ViewBuilder
    private var previewAndErrorSection: some View {
        if let start = parsedStartSeconds, let end = parsedEndSeconds, end >= start + LoopRules.minSpanSeconds {
            let span = end - start
            VStack(alignment: .leading, spacing: 3) {
                Text("Loops \(LoopRules.formatTimestamp(span)) (\(LoopRules.formatTimestamp(start)) → \(LoopRules.formatTimestamp(end)))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(MidtrackTheme.onSurfaceVariant)

                if isLiveSessionMatchingInput, nowPlaying.duration > 1,
                   end > nowPlaying.duration - LoopRules.trackEndMarginSeconds {
                    Text("Track is \(LoopRules.formatTimestamp(nowPlaying.duration)) — B will clamp before the end.")
                        .font(.caption)
                        .foregroundStyle(MidtrackTheme.statusWarning)
                }
            }
        }

        if let errorMessage {
            Text(errorMessage)
                .font(.caption.weight(.medium))
                .foregroundStyle(MidtrackTheme.error)
        }
    }

    private var enabledSwitchRow: some View {
        HStack {
            Text("Rule enabled")
                .font(.body.weight(.medium))
                .foregroundStyle(MidtrackTheme.onSurface)
            Spacer()
            Toggle("Rule enabled", isOn: $ruleEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(MidtrackTheme.primary)
        }
    }

    // MARK: - Logic & Helpers

    private var parsedStartSeconds: Double? { LoopRules.parseTimestamp(startText) }
    private var parsedEndSeconds: Double? { LoopRules.parseTimestamp(endText) }

    private var shouldShowUsePlayingChip: Bool {
        guard nowPlaying.hasTrack else { return false }
        let sameApp = selectedPlayer.isEmpty || selectedPlayer.caseInsensitiveCompare(nowPlaying.app) == .orderedSame
        guard sameApp else { return false }
        return titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(nowPlaying.title) != .orderedSame
    }

    private var isLiveSessionMatchingInput: Bool {
        guard nowPlaying.hasTrack else { return false }
        if !selectedPlayer.isEmpty,
           selectedPlayer.caseInsensitiveCompare(nowPlaying.app) != .orderedSame {
            return false
        }
        let trimmed = titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        let probe = LoopRule(
            id: "probe",
            player: nowPlaying.app,
            titleQuery: trimmed,
            matchMode: matchMode,
            startSeconds: 0,
            endSeconds: LoopRules.minSpanSeconds,
            enabled: true
        )
        return LoopRules.matches(probe, player: nowPlaying.app, trackTitle: nowPlaying.title)
    }

    private var liveMatchResult: Bool? {
        guard nowPlaying.hasTrack,
              !selectedPlayer.isEmpty,
              selectedPlayer.caseInsensitiveCompare(nowPlaying.app) == .orderedSame else {
            return nil
        }
        let trimmed = titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return isLiveSessionMatchingInput
    }

    private func scrubberMaxSeconds(endSec: Int) -> Int {
        if isLiveSessionMatchingInput && nowPlaying.duration > 1 {
            return max(Int(nowPlaying.duration.rounded()), endSec)
        }
        if prefillDuration > 1 {
            return max(Int(prefillDuration.rounded()), endSec)
        }
        return max(Self.defaultOfflineMaxSec, endSec + 30)
    }

    private func maybeSendLiveSeek(sec: Int, force: BooleanLiteralType) {
        guard liveSeekEnabled, isLiveSessionMatchingInput else { return }
        let now = Date()
        if !force && (sec == lastLiveSeekSec || now.timeIntervalSince(lastLiveSeekAt) < Self.liveSeekThrottleSeconds) {
            return
        }
        lastLiveSeekAt = now
        lastLiveSeekSec = sec
        model.seekLive(to: Double(sec), expectedPlayer: nowPlaying.app)
    }

    private func loadContext() {
        switch context {
        case .edit(let ruleId):
            guard let existing = model.loopRules.first(where: { $0.id == ruleId }) else { return }
            editingRuleId = existing.id
            editingCreatedAt = existing.createdAt
            selectedPlayer = existing.player
            titleQuery = existing.titleQuery
            matchMode = existing.matchMode
            startText = LoopRules.formatTimestamp(existing.startSeconds)
            endText = LoopRules.formatTimestamp(existing.endSeconds)
            ruleEnabled = existing.enabled

        case .create(let prefillPlayer, let prefillTitle, let duration):
            editingRuleId = nil
            editingCreatedAt = Date()
            selectedPlayer = prefillPlayer ?? ""
            titleQuery = prefillTitle ?? ""
            matchMode = .contains
            prefillDuration = duration
            let defaultEnd: Double = duration > 30 ? min(duration, 60) : 30
            startText = LoopRules.formatTimestamp(0)
            endText = LoopRules.formatTimestamp(defaultEnd)
            ruleEnabled = true
        }
    }

    private func saveRule() {
        let player = selectedPlayer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !player.isEmpty else {
            errorMessage = "Choose an app for this rule."
            return
        }
        let query = titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            errorMessage = "Enter a track title to match."
            return
        }
        guard let start = parsedStartSeconds else {
            errorMessage = "Enter a valid start time (e.g. 0:45 or 45)."
            return
        }
        guard let end = parsedEndSeconds else {
            errorMessage = "Enter a valid end time (e.g. 1:20 or 80)."
            return
        }
        guard end >= start + LoopRules.minSpanSeconds else {
            errorMessage = "End (B) must be at least 1 second after Start (A)."
            return
        }

        let rule = LoopRule(
            id: editingRuleId ?? UUID().uuidString,
            player: player,
            titleQuery: query,
            matchMode: matchMode,
            startSeconds: start,
            endSeconds: end,
            enabled: ruleEnabled,
            createdAt: editingRuleId != nil ? editingCreatedAt : Date()
        )
        model.upsertLoopRule(rule)
        dismiss()
    }

    private func pickApplicationFromFinder() {
        let panel = NSOpenPanel()
        panel.title = "Choose an App"
        panel.message = "Select the media app this A-B loop rule applies to."
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let bundle = Bundle(url: url)
        let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        selectedPlayer = name
        errorMessage = nil
    }
}
