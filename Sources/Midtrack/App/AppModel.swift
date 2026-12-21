import AppKit
import Foundation
import MidtrackKit
import Observation

/// Top-level sections in Midtrack's main window sidebar.
enum MainSection: String, CaseIterable, Identifiable, Hashable {
    case jump
    case loops
    case players
    case activity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .jump: return "Jump"
        case .loops: return "Loops"
        case .players: return "Players"
        case .activity: return "Activity"
        }
    }

    var systemImage: String {
        switch self {
        case .jump: return "waveform"
        case .loops: return "repeat"
        case .players: return "square.grid.2x2"
        case .activity: return "clock.arrow.circlepath"
        }
    }

    init?(cliName: String) {
        switch cliName.lowercased() {
        case "jump", "overview", "control": self = .jump
        case "loops", "loop": self = .loops
        case "players", "apps": self = .players
        case "activity": self = .activity
        default: return nil
        }
    }
}

/// Identifies which loop rule editor modal to present.
enum LoopEditorContext: Identifiable, Equatable {
    case create(prefillPlayer: String?, prefillTitle: String?, prefillDuration: Double)
    case edit(ruleId: String)

    var id: String {
        switch self {
        case .create(let player, let title, _):
            return "create-\(player ?? "")-\(title ?? "")"
        case .edit(let ruleId):
            return "edit-\(ruleId)"
        }
    }
}

/// Wrapper for presenting `PlayerRuleEditorSheet`.
struct PlayerRuleSheetItem: Identifiable, Equatable {
    let player: String
    var id: String { player }
}

@Observable
@MainActor
final class AppModel {
    // MARK: - Persisted Feature Switches

    /// Auto-jump toggle (independent of A-B loops).
    var enabled: Bool = Prefs.enabled {
        didSet {
            guard enabled != oldValue else { return }
            if !isStaging { Prefs.enabled = enabled }
            if enabled && masterPaused { masterPaused = false }
            AppLog.write("auto-jump enabled -> \(enabled)")
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    /// Independent A-B loops toggle (works even when Auto-jump is off).
    var loopsEnabled: Bool = Prefs.loopsEnabled {
        didSet {
            guard loopsEnabled != oldValue else { return }
            if !isStaging { Prefs.loopsEnabled = loopsEnabled }
            if loopsEnabled && masterPaused { masterPaused = false }
            AppLog.write("A-B loops enabled -> \(loopsEnabled)")
            reEvaluateActiveLoop(seekIfOutsideBounds: loopsEnabled && !masterPaused)
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    /// Global pause switch (pauses both Auto-jump and A-B loops without losing individual toggles).
    var masterPaused: Bool = Prefs.masterPaused {
        didSet {
            guard masterPaused != oldValue else { return }
            if !isStaging { Prefs.masterPaused = masterPaused }
            AppLog.write("masterPaused -> \(masterPaused)")
            reEvaluateActiveLoop(seekIfOutsideBounds: false)
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    var effectiveJumpEnabled: Bool { !masterPaused && enabled }
    var effectiveLoopsEnabled: Bool { !masterPaused && loopsEnabled }
    var isServiceActive: Bool { !masterPaused && (enabled || loopsEnabled) }

    // MARK: - Persisted Jump Rules, Scope, Loops & Appearance

    var settings: SeekSettings = Prefs.settings {
        didSet {
            guard settings != oldValue else { return }
            if !isStaging { Prefs.save(settings) }
            if settings.mode != oldValue.mode {
                AppLog.write("jump mode -> \(settings.mode.rawValue)")
            }
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    var scopeMode: ScopeMode = Prefs.scopeMode {
        didSet {
            guard scopeMode != oldValue else { return }
            if !isStaging { Prefs.scopeMode = scopeMode }
            AppLog.write("scopeMode -> \(scopeMode.rawValue)")
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    var selectedPlayers: Set<String> = Prefs.selectedPlayers {
        didSet {
            guard selectedPlayers != oldValue else { return }
            if !isStaging { Prefs.selectedPlayers = selectedPlayers }
            AppLog.write("selected -> \(selectedPlayers.sorted().joined(separator: ", "))")
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    var excludedPlayers: Set<String> = Prefs.excludedPlayers {
        didSet {
            guard excludedPlayers != oldValue else { return }
            if !isStaging { Prefs.excludedPlayers = excludedPlayers }
            AppLog.write("excluded -> \(excludedPlayers.isEmpty ? "nobody" : excludedPlayers.sorted().joined(separator: ", "))")
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    var playerRules: [String: PlayerRule] = Prefs.playerRules {
        didSet {
            guard playerRules != oldValue else { return }
            if !isStaging { Prefs.playerRules = playerRules }
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    var loopRules: [LoopRule] = Prefs.loopRules {
        didSet {
            guard loopRules != oldValue else { return }
            if !isStaging { Prefs.loopRules = loopRules }
            let prevRule = watcher.activeLoopRule
            reEvaluateActiveLoop(seekIfOutsideBounds: false)
            let newRule = watcher.activeLoopRule
            if let newRule,
               prevRule?.id != newRule.id
                || prevRule?.startSeconds != newRule.startSeconds
                || prevRule?.endSeconds != newRule.endSeconds {
                reEvaluateActiveLoop(seekIfOutsideBounds: true)
            }
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    var themeMode: ThemeMode = Prefs.themeMode {
        didSet {
            guard themeMode != oldValue else { return }
            if !isStaging {
                Prefs.themeMode = themeMode
                AppearanceController.apply(themeMode)
            }
        }
    }

    var openWindowOnLaunch: Bool = Prefs.openWindowOnLaunch {
        didSet {
            guard openWindowOnLaunch != oldValue else { return }
            if !isStaging { Prefs.openWindowOnLaunch = openWindowOnLaunch }
        }
    }

    var hasCompletedOnboarding: Bool = Prefs.hasCompletedOnboarding {
        didSet {
            guard hasCompletedOnboarding != oldValue else { return }
            if !isStaging { Prefs.hasCompletedOnboarding = hasCompletedOnboarding }
        }
    }

    // MARK: - Navigation, Sheets & Window Triggers

    var selectedSection: MainSection = .jump
    var showWelcomeSheet = false
    var editingLoopSheet: LoopEditorContext?
    var editingPlayerRuleSheet: PlayerRuleSheetItem?
    /// Suppresses automatic A-B loop-back seeks while the user auditions A/B handles in `LoopRuleEditorSheet`.
    var isAuditioningLoop = false

    /// Monotonic counters observed by `MenuBarLabel` to open scenes from anywhere.
    private(set) var openMainWindowTrigger = 0
    private(set) var openAboutWindowTrigger = 0

    // MARK: - Live State

    private(set) var seenPlayers: [String] = Prefs.seenPlayers
    private(set) var activePlayer: String?
    private(set) var readerState: JXAReader.State = .starting
    private(set) var statusSummary = "Waiting for playback"
    private(set) var rawStatusText = "Starting…"
    private(set) var lastJumpText: String
    private(set) var activity: [ActivityEntry] = []
    private(set) var hintMessage: String?
    private(set) var errorMessage: String?

    let nowPlaying = NowPlayingState()
    let loginItem = LoginItemController()

    let appVersion: String
    let appBuild: String

    // MARK: - Slider Convenience Bindings

    var minDurationSecondsDouble: Double {
        get { Double(settings.minDurationSeconds) }
        set {
            let snapped = Int((newValue / 15).rounded()) * 15
            settings.minDurationSeconds = max(0, min(300, snapped))
        }
    }

    var maxTargetPercentSliderValue: Double {
        get {
            if settings.maxTargetPercent <= 0 || settings.maxTargetPercent >= 100 {
                return 100
            }
            return Double(min(max(settings.maxTargetPercent, 30), 95))
        }
        set {
            let snapped = Int((newValue / 5).rounded()) * 5
            settings.maxTargetPercent = snapped >= 100 ? 0 : max(30, snapped)
        }
    }

    // MARK: - Computed Summaries

    var enabledLoopCount: Int {
        loopRules.filter(\.enabled).count
    }

    var customRuleCount: Int {
        playerRules.count
    }

    var autoJumpSubtitle: String {
        if masterPaused { return "Paused globally — resume from toolbar or menu bar" }
        if !enabled { return "Off — new songs play from 0:00" }
        switch scopeMode {
        case .all:
            return "Active across all music apps"
        case .selected:
            switch selectedPlayers.count {
            case 0: return "No apps selected — choose apps to seek"
            case 1: return "Active in 1 selected app"
            default: return "Active in \(selectedPlayers.count) selected apps"
            }
        case .excluded:
            switch excludedPlayers.count {
            case 0: return "Active across all music apps"
            case 1: return "Active everywhere except 1 app"
            default: return "Active everywhere except \(excludedPlayers.count) apps"
            }
        }
    }

    var scopeBadgeText: String {
        switch scopeMode {
        case .all:
            return "All apps"
        case .selected:
            return selectedPlayers.isEmpty ? "Pick apps" : "\(selectedPlayers.count) selected"
        case .excluded:
            return excludedPlayers.isEmpty ? "None excluded" : "\(excludedPlayers.count) excluded"
        }
    }

    var scopeNeedsWarning: Bool {
        scopeMode == .selected && selectedPlayers.isEmpty
    }

    var scopeSummaryText: String {
        let base: String
        switch scopeMode {
        case .all:
            base = "Seeking in every music player. Customize any player for its own jump rule."
        case .selected:
            switch selectedPlayers.count {
            case 0: base = "No apps selected yet — turn on at least one player."
            case 1: base = "Seeking only in 1 selected app."
            default: base = "Seeking only in \(selectedPlayers.count) selected apps."
            }
        case .excluded:
            switch excludedPlayers.count {
            case 0: base = "Seeking in all apps. Turn on apps to exclude them."
            case 1: base = "Skipping 1 excluded app; seeking in all others."
            default: base = "Skipping \(excludedPlayers.count) excluded apps; seeking in all others."
            }
        }
        if customRuleCount > 0 {
            let suffix = customRuleCount == 1 ? "1 custom app rule" : "\(customRuleCount) custom app rules"
            return "\(base) · \(suffix)"
        }
        return base
    }

    var loopsMasterSubtitle: String {
        if masterPaused { return "Paused globally — resume to activate loop rules" }
        if !loopsEnabled { return "Off — loop rules are paused" }
        return "Matching tracks loop A→B and override Auto-jump"
    }

    /// All known players ordered with Playing Now -> Scoped/Custom -> Recently seen.
    var orderedPlayers: [String] {
        var combined = seenPlayers
        for name in selectedPlayers.union(excludedPlayers).union(Set(playerRules.keys)).sorted() where !combined.contains(name) {
            combined.append(name)
        }
        for rule in loopRules where !combined.contains(rule.player) {
            combined.append(rule.player)
        }
        return combined.sorted { lhs, rhs in
            let rankL = playerSortRank(lhs)
            let rankR = playerSortRank(rhs)
            if rankL != rankR { return rankL < rankR }
            let idxL = seenPlayers.firstIndex(of: lhs) ?? Int.max
            let idxR = seenPlayers.firstIndex(of: rhs) ?? Int.max
            if idxL != idxR { return idxL < idxR }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }

    private func playerSortRank(_ player: String) -> Int {
        if player == activePlayer { return 0 }
        switch scopeMode {
        case .selected where selectedPlayers.contains(player): return 1
        case .excluded where excludedPlayers.contains(player): return 1
        default: break
        }
        if playerRules[player] != nil { return 2 }
        return 3
    }

    var panelFootnote: String {
        var parts: [String] = []
        if enabledLoopCount > 0 {
            let loopTag = enabledLoopCount == 1 ? "1 loop" : "\(enabledLoopCount) loops"
            parts.append(effectiveLoopsEnabled ? loopTag : "\(loopTag) off")
        }
        if settings.guardrailsEnabled {
            var limits: [String] = []
            if settings.minDurationSeconds > 0 {
                limits.append(">\(SeekLogic.format(Double(settings.minDurationSeconds)))")
            }
            if (1...99).contains(settings.maxTargetPercent) {
                limits.append("≤\(settings.maxTargetPercent)%")
            }
            parts.append(limits.isEmpty ? "Guardrails on" : "Guardrails \(limits.joined(separator: ", "))")
        } else {
            parts.append("Guardrails off")
        }
        parts.append(settings.seekOnAutoNext ? "Auto-next on" : "Manual skips only")
        return parts.joined(separator: " · ")
    }

    // MARK: - Private

    @ObservationIgnored private let watcher = Watcher()
    @ObservationIgnored private var reader: JXAReader?
    @ObservationIgnored private var latest: JXAReader.Snapshot?
    @ObservationIgnored private var healthTimer: Timer?
    @ObservationIgnored private var loopCheckTimer: Timer?
    @ObservationIgnored private var visibleSurfaces = 0
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var hasSeenTrack = false
    @ObservationIgnored private var isStaging = false
    @ObservationIgnored private let launchAt = Date()
    @ObservationIgnored private var lastTrackSeenAt = Date()
    private static let maxActivityEntries = 50

    init() {
        appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.1.0"
        appBuild = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "4"
        lastJumpText = Prefs.lastJumpTitle.map { "Last jump: \($0) → \(SeekLogic.format(Prefs.lastJumpAt))" }
            ?? "Ready for music — play a track to begin"
        AppLog.write("AppModel init (bundle \(Bundle.main.bundleIdentifier ?? "-"))")
    }

    /// Called once after `NSApplication.didFinishLaunchingNotification`.
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        AppLog.write("start")
        Prefs.forgetRetiredKeys()
        AppearanceController.apply(themeMode)

        wireWatcher()

        let script = JXAReader.defaultScriptURL()
        if FileManager.default.fileExists(atPath: script.path) {
            let reader = JXAReader(scriptPath: script.path)
            reader.onSnapshot = { [weak self] snapshot in
                Task { @MainActor [weak self] in
                    self?.received(snapshot)
                }
            }
            reader.onStateChange = { [weak self] state in
                Task { @MainActor [weak self] in
                    self?.readerState = state
                }
            }
            reader.start()
            self.reader = reader
            readerState = .starting
        } else {
            readerState = .missingScript
            errorMessage = "reader.js was not found at \(script.path)."
            AppLog.write("reader.js missing at \(script.path)")
        }

        if !MediaRemote.isAvailable {
            errorMessage = "MRMediaRemoteSetElapsedTime is unavailable — jumping is disabled."
        }

        startHealthTimer()
    }

    func shutdown() {
        reader?.stop()
        healthTimer?.invalidate()
        healthTimer = nil
        stopLoopCheckTimer()
        AppLog.flush()
    }

    // MARK: - Watcher Wiring & Adaptive Loop Timer

    private func wireWatcher() {
        watcher.settings = { [weak self] in self?.settings ?? Prefs.settings }
        watcher.playerRule = { [weak self] player in
            guard let player, !player.isEmpty else { return nil }
            return self?.playerRules[player]
        }
        watcher.isEnabled = { [weak self] in self?.effectiveJumpEnabled ?? Prefs.effectiveJumpEnabled }
        watcher.isLoopsEnabled = { [weak self] in self?.effectiveLoopsEnabled ?? Prefs.effectiveLoopsEnabled }
        watcher.loopRules = { [weak self] in self?.loopRules ?? Prefs.loopRules }
        watcher.isAuditioningLoop = { [weak self] in self?.isAuditioningLoop ?? false }
        watcher.ignoresPlayer = { [weak self] player in
            guard let self else { return !Prefs.isPlayerAllowed(player) }
            return !self.isPlayerAllowed(player)
        }
        watcher.onEvent = { [weak self] event in
            guard let self else { return }
            self.statusSummary = event.userSummary
            self.rawStatusText = event.logMessage
            AppLog.write(event.logMessage)
            if let entry = ActivityEntry.from(event) {
                self.appendActivity(entry)
            }
        }
        watcher.onSeek = { [weak self] title, target in
            self?.lastJumpText = "Last jump: \(title) → \(SeekLogic.format(target))"
        }
    }

    private func reEvaluateActiveLoop(seekIfOutsideBounds: Bool) {
        watcher.evaluateActiveLoop(for: latest, seekIfOutsideBounds: seekIfOutsideBounds)
        scheduleLoopCheckIfNeeded()
    }

    private func scheduleLoopCheckIfNeeded() {
        stopLoopCheckTimer()
        guard let delay = watcher.checkActiveLoopTimerTick(for: latest) else { return }
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleLoopCheckIfNeeded()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        loopCheckTimer = timer
    }

    private func stopLoopCheckTimer() {
        loopCheckTimer?.invalidate()
        loopCheckTimer = nil
    }

    private func appendActivity(_ entry: ActivityEntry) {
        activity.insert(entry, at: 0)
        if activity.count > Self.maxActivityEntries {
            activity.removeLast(activity.count - Self.maxActivityEntries)
        }
    }

    // MARK: - Snapshot Handling

    private func received(_ snapshot: JXAReader.Snapshot?) {
        latest = snapshot
        if let player = snapshot?.app, !player.isEmpty, player != activePlayer {
            activePlayer = player
            AppIconCache.shared.clearMissing()
            if !isStaging {
                Prefs.rememberPlayer(player)
                seenPlayers = Prefs.seenPlayers
            }
        }
        if snapshot?.identity != nil {
            hasSeenTrack = true
            lastTrackSeenAt = Date()
        }
        watcher.tick(snapshot)
        scheduleLoopCheckIfNeeded()
        if visibleSurfaces > 0 { publishNowPlaying() }
    }

    private func publishNowPlaying() {
        let player = latest?.app
        let effective = config(for: player)
        let hasCustom = player.map { playerRules[$0] != nil } ?? false
        let activeLoop = effectiveLoopsEnabled ? watcher.activeLoopRule : nil
        let activeBounds = effectiveLoopsEnabled ? watcher.activeLoopBounds : nil
        let pausedMatch: LoopRule? = {
            guard activeLoop == nil, let latest, latest.identity != nil else { return nil }
            return LoopRules.findMatchingRule(
                loopRules,
                player: latest.app,
                trackTitle: latest.title,
                includeDisabled: true
            )
        }()
        let eligibility = watcher.jumpEligibility(for: latest)
        nowPlaying.update(
            with: latest,
            effectiveSettings: effective,
            hasCustomRule: hasCustom,
            activeLoop: activeLoop,
            activeLoopBounds: activeBounds,
            pausedMatchingLoop: pausedMatch,
            eligibility: eligibility
        )
    }

    func uiAppeared() {
        visibleSurfaces += 1
        guard visibleSurfaces == 1 else { return }
        publishNowPlaying()
    }

    func uiDisappeared() {
        visibleSurfaces = max(0, visibleSurfaces - 1)
    }

    // MARK: - Global & Feature Actions

    func requestOpenMainWindow() {
        openMainWindowTrigger += 1
    }

    func requestOpenAboutWindow() {
        openAboutWindowTrigger += 1
    }

    func requestShowWelcome() {
        hasCompletedOnboarding = false
        showWelcomeSheet = true
        requestOpenMainWindow()
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
        showWelcomeSheet = false
        start()
    }

    /// Global pause/resume toggle (matching `song-seeker`'s `toggleGlobalActive`).
    func toggleGlobalActive() {
        if isServiceActive {
            masterPaused = true
        } else if masterPaused {
            if enabled || loopsEnabled {
                masterPaused = false
            } else {
                enabled = true
            }
        } else {
            enabled = true
        }
    }

    func toggleAutoJump() {
        enabled.toggle()
    }

    func toggleLoopsEnabled() {
        loopsEnabled.toggle()
    }

    func setMode(_ mode: Prefs.Mode) {
        settings.mode = mode
    }

    func toggleGuardrails() {
        settings.guardrailsEnabled.toggle()
    }

    func jumpNow() {
        let message = watcher.jumpNow(latest)
        rawStatusText = message
        if !message.hasPrefix("SEEK (manual)") && !message.hasPrefix("LOOP SEEK") {
            statusSummary = message
            AppLog.write("jump now: \(message)")
        } else {
            scheduleLoopCheckIfNeeded()
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    func restartTrack() {
        let message = watcher.restartTrack(latest)
        rawStatusText = message
        if nowPlaying.hasTrack {
            nowPlaying.elapsed = 0
            nowPlaying.timestamp = Date().timeIntervalSince1970
        }
        if visibleSurfaces > 0 { publishNowPlaying() }
    }

    func scrub(to seconds: Double) {
        guard watcher.seekManual(to: seconds, snapshot: latest) else { return }
        nowPlaying.elapsed = max(0, min(seconds, nowPlaying.duration))
        nowPlaying.timestamp = Date().timeIntervalSince1970
        AppLog.write("SCRUB -> \(SeekLogic.format(seconds))")
    }

    func seekLive(to seconds: Double, expectedPlayer: String?) {
        guard watcher.seekLive(to: seconds, expectedPlayer: expectedPlayer, snapshot: latest) else { return }
        nowPlaying.elapsed = max(0, min(seconds, nowPlaying.duration > 0 ? nowPlaying.duration : seconds))
        nowPlaying.timestamp = Date().timeIntervalSince1970
    }

    // MARK: - App Scope & Per-App Rules

    func isPlayerAllowed(_ player: String?) -> Bool {
        AppScope.allows(
            mode: scopeMode,
            selected: selectedPlayers,
            excluded: excludedPlayers,
            player: player
        )
    }

    func config(for player: String?) -> SeekSettings {
        guard let player, !player.isEmpty else { return settings }
        return PlayerRules.effective(global: settings, override: playerRules[player])
    }

    func hasCustomRule(for player: String) -> Bool {
        playerRules[player] != nil
    }

    func setPlayerSelected(_ player: String, selected: Bool) {
        var next = selectedPlayers
        if selected { next.insert(player) } else { next.remove(player) }
        selectedPlayers = next
    }

    func setPlayerExcluded(_ player: String, excluded: Bool) {
        var next = excludedPlayers
        if excluded { next.insert(player) } else { next.remove(player) }
        excludedPlayers = next
    }

    func clearScopeSelection() {
        switch scopeMode {
        case .selected: selectedPlayers = []
        case .excluded: excludedPlayers = []
        case .all: break
        }
    }

    func setPlayerRule(_ rule: PlayerRule, for player: String) {
        var next = playerRules
        next[player] = rule
        playerRules = next
    }

    func clearPlayerRule(for player: String) {
        var next = playerRules
        if next.removeValue(forKey: player) != nil {
            playerRules = next
        }
    }

    func openPlayerRuleEditor(for player: String) {
        editingPlayerRuleSheet = PlayerRuleSheetItem(player: player)
        requestOpenMainWindow()
    }

    func addPlayer(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !isStaging {
            Prefs.rememberPlayer(trimmed)
            seenPlayers = Prefs.seenPlayers
        } else if !seenPlayers.contains(trimmed) {
            seenPlayers.insert(trimmed, at: 0)
        }
        switch scopeMode {
        case .selected:
            setPlayerSelected(trimmed, selected: true)
        case .excluded:
            setPlayerExcluded(trimmed, excluded: true)
        case .all:
            break
        }
    }

    func removePlayer(_ player: String) {
        if !isStaging {
            Prefs.removeSeenPlayer(player)
            seenPlayers = Prefs.seenPlayers
            selectedPlayers = Prefs.selectedPlayers
            excludedPlayers = Prefs.excludedPlayers
            playerRules = Prefs.playerRules
        } else {
            seenPlayers.removeAll { $0 == player }
            selectedPlayers.remove(player)
            excludedPlayers.remove(player)
            playerRules.removeValue(forKey: player)
        }
    }

    func refreshPlayers() {
        AppIconCache.shared.clearMissing()
        if !isStaging {
            seenPlayers = Prefs.seenPlayers
        }
    }

    // MARK: - A-B Loop CRUD & Sheets

    func upsertLoopRule(_ rule: LoopRule) {
        guard LoopRules.isValid(rule) else { return }
        var next = loopRules
        if let idx = next.firstIndex(where: { $0.id == rule.id }) {
            next[idx] = rule
        } else {
            next.insert(rule, at: 0)
        }
        next.sort { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.titleQuery.localizedCaseInsensitiveCompare(rhs.titleQuery) == .orderedAscending
        }
        loopRules = next
        if !seenPlayers.contains(rule.player) {
            if !isStaging {
                Prefs.rememberPlayer(rule.player)
                seenPlayers = Prefs.seenPlayers
            } else {
                seenPlayers.insert(rule.player, at: 0)
            }
        }
    }

    func setLoopRuleEnabled(id: String, enabled: Bool) {
        var next = loopRules
        guard let idx = next.firstIndex(where: { $0.id == id }) else { return }
        guard next[idx].enabled != enabled else { return }
        next[idx].enabled = enabled
        loopRules = next
    }

    func deleteLoopRule(id: String) {
        var next = loopRules
        next.removeAll { $0.id == id }
        loopRules = next
    }

    func duplicateLoopRule(_ rule: LoopRule) {
        let copy = LoopRule(
            id: UUID().uuidString,
            player: rule.player,
            titleQuery: rule.titleQuery,
            matchMode: rule.matchMode,
            startSeconds: rule.startSeconds,
            endSeconds: rule.endSeconds,
            enabled: rule.enabled,
            createdAt: Date()
        )
        upsertLoopRule(copy)
    }

    func openNewLoopEditor(prefillPlayer: String? = nil) {
        let player = prefillPlayer ?? (nowPlaying.hasTrack ? nowPlaying.app : nil)
        let duration = nowPlaying.hasTrack ? nowPlaying.duration : 0
        editingLoopSheet = .create(prefillPlayer: player, prefillTitle: nil, prefillDuration: duration)
        selectedSection = .loops
        requestOpenMainWindow()
    }

    func openLoopEditor(ruleId: String) {
        editingLoopSheet = .edit(ruleId: ruleId)
        requestOpenMainWindow()
    }

    func openLoopEditorForCurrentTrack() {
        guard nowPlaying.hasTrack else {
            openNewLoopEditor()
            return
        }
        if let existingId = nowPlaying.activeLoopRuleId
            ?? LoopRules.findMatchingRule(
                loopRules,
                player: nowPlaying.app,
                trackTitle: nowPlaying.title,
                includeDisabled: true
            )?.id {
            editingLoopSheet = .edit(ruleId: existingId)
        } else {
            editingLoopSheet = .create(
                prefillPlayer: nowPlaying.app.isEmpty ? nil : nowPlaying.app,
                prefillTitle: nowPlaying.title,
                prefillDuration: nowPlaying.duration
            )
        }
        requestOpenMainWindow()
    }

    /// Suggested app names for the Loop Editor app picker (seen + running media-capable apps).
    func availableAppNamesForPicker() -> [String] {
        var result = orderedPlayers
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap(\.localizedName)
            .filter { $0 != "Midtrack" && $0 != "Finder" }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        for name in running where !result.contains(name) {
            result.append(name)
        }
        return result
    }

    // MARK: - Maintenance & Diagnostics

    func resetRuleToDefaults() {
        settings = Prefs.defaultSettings
        AppLog.write("rule reset to defaults")
    }

    func clearActivity() {
        activity.removeAll()
    }

    func clearLog() {
        AppLog.clear()
    }

    func revealLog() {
        try? FileManager.default.createDirectory(at: AppLog.url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([AppLog.url])
    }

    func openLog() {
        try? FileManager.default.createDirectory(at: AppLog.url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        NSWorkspace.shared.open(AppLog.url)
    }

    func copyDiagnosticReport() {
        var lines = [
            "Midtrack \(appVersion) (\(appBuild))",
            "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Status: \(isServiceActive ? "active" : "paused") (auto-jump \(enabled ? "on" : "off"), loops \(loopsEnabled ? "on" : "off"), masterPaused \(masterPaused))",
            "Rule: \(SeekLogic.describe(settings))\(settings.guardrailSummary)",
            "Auto-next: \(settings.seekOnAutoNext ? "on" : "off")",
            "App scope: \(scopeMode.rawValue) (selected: \(selectedPlayers.count), excluded: \(excludedPlayers.count), custom rules: \(playerRules.count))",
            "A-B loops: \(loopRules.count) total (\(enabledLoopCount) enabled)",
            "Seen players: \(seenPlayers.isEmpty ? "none yet" : seenPlayers.joined(separator: ", "))",
            "Reader: \(readerState.label)",
            "Seek API: \(MediaRemote.isAvailable ? "available" : "unavailable")",
            "Log: \(AppLog.url.path)",
        ]
        if let activePlayer {
            lines.append("Active player: \(activePlayer)")
        }
        if let activeLoop = nowPlaying.activeLoopRangeLabel {
            lines.append("Active A-B loop: \(activeLoop)")
        }
        if !rawStatusText.isEmpty {
            lines.append("Last event: \(rawStatusText)")
        }
        if let errorMessage {
            lines.append("Error: \(errorMessage)")
        }
        if let hintMessage {
            lines.append("Hint: \(hintMessage)")
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(lines.joined(separator: "\n"), forType: .string)
    }

    func quit() {
        AppLog.write("quit")
        shutdown()
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Preview Staging (for off-screen renders)

    func stageForPreview(snapshot: JXAReader.Snapshot?) {
        isStaging = true
        defer { isStaging = false }

        wireWatcher()
        watcher.seek = { _ in true }
        watcher.recordJump = { _, _ in }

        masterPaused = false
        enabled = true
        loopsEnabled = true
        settings = SeekSettings(
            mode: .relative,
            absoluteSeconds: 60,
            relativePercent: 25,
            randomMin: 15,
            randomMax: 60,
            seekOnAutoNext: true,
            guardrailsEnabled: false,
            minDurationSeconds: 90,
            maxTargetPercent: 80
        )
        scopeMode = .excluded
        selectedPlayers = ["YouTube Music", "Spotify"]
        excludedPlayers = ["Google Chrome", "IINA"]
        seenPlayers = ["YouTube Music", "Spotify", "Apple Music", "Google Chrome", "IINA"]
        playerRules = [
            "Spotify": PlayerRule(
                mode: .random,
                absoluteSeconds: 60,
                relativePercent: 25,
                randomMin: 20,
                randomMax: 60,
                seekOnAutoNext: true
            ),
        ]

        let now = Date()
        loopRules = [
            LoopRule(
                id: "preview-loop-1",
                player: "YouTube Music",
                titleQuery: "Nights Like This",
                matchMode: .contains,
                startSeconds: 45,
                endSeconds: 92,
                enabled: true,
                createdAt: now.addingTimeInterval(-600)
            ),
            LoopRule(
                id: "preview-loop-2",
                player: "YouTube Music",
                titleQuery: "Bohemian Rhapsody",
                matchMode: .exact,
                startSeconds: 248,
                endSeconds: 295,
                enabled: true,
                createdAt: now.addingTimeInterval(-1200)
            ),
            LoopRule(
                id: "preview-loop-3",
                player: "Spotify",
                titleQuery: "Midnight City",
                matchMode: .contains,
                startSeconds: 184,
                endSeconds: 222,
                enabled: false,
                createdAt: now.addingTimeInterval(-1800)
            ),
        ]

        activity = [
            ActivityEntry(
                date: now.addingTimeInterval(-95),
                kind: .restarted,
                title: "Sudah",
                artist: "Ahmad Band",
                player: "YouTube Music",
                detail: "Restarted to 0:00"
            ),
            ActivityEntry(
                date: now.addingTimeInterval(-180),
                kind: .skipped,
                title: "Short teaser clip",
                artist: "Studio Channel",
                player: "YouTube Music",
                detail: "Skipped · under 1:30"
            ),
            ActivityEntry(
                date: now.addingTimeInterval(-310),
                kind: .jumped,
                title: "Midnight City",
                artist: "M83",
                player: "Spotify",
                detail: "Jumped to 1:18"
            ),
        ]

        received(JXAReader.Snapshot(
            app: "Preview",
            title: "Previous track",
            artist: "Example artist",
            duration: 200,
            elapsed: 5,
            rate: 1,
            timestamp: now.timeIntervalSince1970
        ))

        let staged = JXAReader.Snapshot(
            app: "YouTube Music",
            title: "Nights Like This",
            artist: "Kehlani",
            duration: 214,
            elapsed: 64,
            rate: 1,
            timestamp: now.timeIntervalSince1970
        )

        activity.removeAll { $0.player == "Preview" }
        received(staged)
        readerState = .running
        uiAppeared()
    }

    // MARK: - Health Timer

    private func startHealthTimer() {
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.healthTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        healthTimer = timer
    }

    private func healthTick() {
        let quietFor = Date().timeIntervalSince(hasSeenTrack ? lastTrackSeenAt : launchAt)
        let newHint: String?
        if isServiceActive, !hasSeenTrack, quietFor > 25 {
            newHint = "No media session detected yet. Play something in any music app or browser."
        } else {
            newHint = nil
        }
        if newHint != hintMessage {
            hintMessage = newHint
        }
    }
}
