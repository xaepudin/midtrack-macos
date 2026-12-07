import AppKit
import Foundation
import MidtrackKit
import Observation

/// Top-level sections in Midtrack's main window sidebar.
enum MainSection: String, CaseIterable, Identifiable, Hashable {
    case overview
    case players
    case activity

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .players: return "Players"
        case .activity: return "Activity"
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "waveform"
        case .players: return "speaker.wave.2"
        case .activity: return "clock"
        }
    }

    init?(cliName: String) {
        switch cliName.lowercased() {
        case "overview", "control": self = .overview
        case "players": self = .players
        case "activity": self = .activity
        default: return nil
        }
    }
}

@Observable
@MainActor
final class AppModel {
    // MARK: - Persisted Settings

    var enabled: Bool = Prefs.enabled {
        didSet {
            guard enabled != oldValue else { return }
            if !isStaging { Prefs.enabled = enabled }
            AppLog.write("enabled -> \(enabled)")
            refreshSummary()
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    var settings: SeekSettings = Prefs.settings {
        didSet {
            guard settings != oldValue else { return }
            if !isStaging { Prefs.save(settings) }
            if settings.mode != oldValue.mode {
                AppLog.write("jump mode -> \(settings.mode.rawValue)")
            }
            refreshSummary()
            if visibleSurfaces > 0 { publishNowPlaying() }
        }
    }

    var ignoredPlayers: Set<String> = Prefs.ignoredPlayers {
        didSet {
            guard ignoredPlayers != oldValue else { return }
            if !isStaging { Prefs.ignoredPlayers = ignoredPlayers }
            AppLog.write("ignoring -> \(ignoredPlayers.isEmpty ? "nobody" : ignoredPlayers.sorted().joined(separator: ", "))")
            refreshSummary()
            if visibleSurfaces > 0 { publishNowPlaying() }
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

    // MARK: - Navigation & Window Triggers

    var selectedSection: MainSection = .overview
    var showWelcomeSheet = false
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

    // MARK: - Slider & Toggle Convenience Bindings (eliminates Binding(get:set:) in Views)

    var absoluteSecondsDouble: Double {
        get { Double(settings.absoluteSeconds) }
        set {
            let snapped = Int((newValue / 5).rounded()) * 5
            settings.absoluteSeconds = max(5, snapped)
        }
    }

    var relativePercentDouble: Double {
        get { Double(settings.relativePercent) }
        set { settings.relativePercent = Int(newValue.rounded()) }
    }

    var minDurationSecondsDouble: Double {
        get { Double(settings.minDurationSeconds) }
        set {
            let snapped = Int((newValue / 15).rounded()) * 15
            settings.minDurationSeconds = max(0, min(300, snapped))
        }
    }

    var maxTargetPercentDouble: Double {
        get { Double(settings.maxTargetPercent) }
        set {
            let snapped = Int((newValue / 5).rounded()) * 5
            settings.maxTargetPercent = max(0, min(100, snapped))
        }
    }

    /// Intuitive UI semantics: `true` = Midtrack jumps this player, `false` = ignored.
    subscript(playerActive player: String) -> Bool {
        get { !ignoredPlayers.contains(player) }
        set { setPlayerActive(newValue, for: player) }
    }

    // MARK: - Computed Summaries

    var activePlayerCount: Int {
        seenPlayers.filter { !ignoredPlayers.contains($0) }.count
    }

    var ignoredPlayerCount: Int {
        seenPlayers.filter { ignoredPlayers.contains($0) }.count
    }

    /// Players sorted with the currently playing app first, then most recently seen.
    var orderedPlayers: [String] {
        var list = seenPlayers
        for ignored in ignoredPlayers.sorted() where !list.contains(ignored) {
            list.append(ignored)
        }
        if let active = activePlayer, let idx = list.firstIndex(of: active), idx != 0 {
            list.remove(at: idx)
            list.insert(active, at: 0)
        }
        return list
    }

    var panelFootnote: String {
        var parts: [String] = []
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
    @ObservationIgnored private var visibleSurfaces = 0
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var hasSeenTrack = false
    @ObservationIgnored private var isStaging = false
    @ObservationIgnored private let launchAt = Date()
    @ObservationIgnored private var lastTrackSeenAt = Date()
    private static let maxActivityEntries = 50

    init() {
        appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0.0"
        appBuild = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "3"
        lastJumpText = Prefs.lastJumpTitle.map { "\($0) → \(SeekLogic.format(Prefs.lastJumpAt))" } ?? "None yet"
        AppLog.write("AppModel init (bundle \(Bundle.main.bundleIdentifier ?? "-"))")
    }

    /// Called once after `NSApplication.didFinishLaunchingNotification`.
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        AppLog.write("start")
        Prefs.forgetRetiredKeys()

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
                    self?.refreshSummary()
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

        refreshSummary()
        startHealthTimer()
    }

    func shutdown() {
        reader?.stop()
        healthTimer?.invalidate()
        healthTimer = nil
        AppLog.flush()
    }

    // MARK: - Watcher Wiring

    private func wireWatcher() {
        watcher.settings = { [weak self] in self?.settings ?? Prefs.settings }
        watcher.isEnabled = { [weak self] in self?.enabled ?? Prefs.enabled }
        watcher.ignoresPlayer = { [weak self] player in
            guard let player, !player.isEmpty else { return false }
            return self?.ignoredPlayers.contains(player) ?? Prefs.ignoresPlayer(player)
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
            self?.lastJumpText = "\(title) → \(SeekLogic.format(target))"
        }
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
        if visibleSurfaces > 0 { publishNowPlaying() }
    }

    private func publishNowPlaying() {
        let eligibility = watcher.jumpEligibility(for: latest)
        nowPlaying.update(with: latest, settings: settings, eligibility: eligibility)
    }

    func uiAppeared() {
        visibleSurfaces += 1
        guard visibleSurfaces == 1 else { return }
        publishNowPlaying()
    }

    func uiDisappeared() {
        visibleSurfaces = max(0, visibleSurfaces - 1)
    }

    // MARK: - Actions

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

    func toggleEnabled() {
        enabled.toggle()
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
        if !message.hasPrefix("SEEK (manual)") {
            statusSummary = message
            AppLog.write("jump now: \(message)")
        } else if visibleSurfaces > 0 {
            publishNowPlaying()
        }
    }

    func scrub(to seconds: Double) {
        guard watcher.seekManual(to: seconds, snapshot: latest) else { return }
        nowPlaying.elapsed = max(0, min(seconds, nowPlaying.duration))
        AppLog.write("SCRUB -> \(SeekLogic.format(seconds))")
    }

    func isPlayerActive(_ player: String) -> Bool {
        !ignoredPlayers.contains(player)
    }

    func setPlayerActive(_ active: Bool, for player: String) {
        var updated = ignoredPlayers
        if active {
            updated.remove(player)
        } else {
            updated.insert(player)
        }
        ignoredPlayers = updated
    }

    func togglePlayerActive(_ player: String) {
        setPlayerActive(!isPlayerActive(player), for: player)
    }

    func addPlayer(_ name: String, active: Bool = false) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !isStaging {
            Prefs.rememberPlayer(trimmed)
            seenPlayers = Prefs.seenPlayers
        } else if !seenPlayers.contains(trimmed) {
            seenPlayers.insert(trimmed, at: 0)
        }
        setPlayerActive(active, for: trimmed)
    }

    func removePlayer(_ player: String) {
        if !isStaging {
            Prefs.removeSeenPlayer(player)
            seenPlayers = Prefs.seenPlayers
            ignoredPlayers = Prefs.ignoredPlayers
        } else {
            seenPlayers.removeAll { $0 == player }
            ignoredPlayers.remove(player)
        }
    }

    func clearInactivePlayers() {
        let keep = activePlayer
        for player in seenPlayers where player != keep && !ignoredPlayers.contains(player) {
            removePlayer(player)
        }
    }

    func refreshPlayers() {
        AppIconCache.shared.clearMissing()
        if !isStaging {
            seenPlayers = Prefs.seenPlayers
        }
    }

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
            "Seeking: \(enabled ? "on" : "off")",
            "Rule: \(SeekLogic.describe(settings))\(settings.guardrailSummary)",
            "Auto-next: \(settings.seekOnAutoNext ? "on" : "off")",
            "Ignoring: \(ignoredPlayers.isEmpty ? "nobody" : ignoredPlayers.sorted().joined(separator: ", "))",
            "Seen players: \(seenPlayers.isEmpty ? "none yet" : seenPlayers.joined(separator: ", "))",
            "Reader: \(readerState.label)",
            "Seek API: \(MediaRemote.isAvailable ? "available" : "unavailable")",
            "Log: \(AppLog.url.path)",
        ]
        if let activePlayer {
            lines.append("Active player: \(activePlayer)")
        }
        if !rawStatusText.isEmpty {
            lines.append("Status: \(rawStatusText)")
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

        enabled = true
        settings = SeekSettings(
            mode: .random,
            absoluteSeconds: 90,
            relativePercent: 25,
            randomMin: 20,
            randomMax: 60,
            seekOnAutoNext: true,
            guardrailsEnabled: true,
            minDurationSeconds: 90,
            maxTargetPercent: 80
        )
        seenPlayers = ["YouTube Music", "Spotify", "Apple Music", "Google Chrome", "IINA"]
        ignoredPlayers = ["Google Chrome", "IINA"]

        // Populate realistic recent history before the current track.
        let now = Date()
        activity = [
            ActivityEntry(
                date: now.addingTimeInterval(-45),
                kind: .skipped,
                title: "Short teaser clip",
                artist: "Studio Channel",
                player: "YouTube Music",
                detail: "Skipped · under 1:30"
            ),
            ActivityEntry(
                date: now.addingTimeInterval(-120),
                kind: .ignored,
                title: "Google Chrome",
                player: "Google Chrome",
                detail: "Ignored player"
            ),
            ActivityEntry(
                date: now.addingTimeInterval(-240),
                kind: .jumped,
                title: "Midnight City",
                artist: "M83",
                player: "Spotify",
                detail: "Jumped to 1:18"
            ),
            ActivityEntry(
                date: now.addingTimeInterval(-410),
                kind: .baseline,
                title: "Intro (Live)",
                artist: "The xx",
                player: "Spotify",
                detail: "Baseline · next track jumps"
            ),
        ]

        // Drive the real watcher through a baseline + live/sample track change.
        received(JXAReader.Snapshot(
            app: "Preview",
            title: "Previous track",
            artist: "Example artist",
            duration: 200,
            elapsed: 5,
            rate: 1,
            timestamp: now.timeIntervalSince1970
        ))

        let staged: JXAReader.Snapshot
        if let snapshot,
           snapshot.identity != nil,
           let app = snapshot.app,
           !ignoredPlayers.contains(app),
           !(snapshot.artist ?? "").isEmpty {
            staged = JXAReader.Snapshot(
                app: app,
                title: snapshot.title ?? "Nights Like This",
                artist: snapshot.artist ?? "Kehlani",
                duration: snapshot.duration > 60 ? snapshot.duration : 214,
                elapsed: 34,
                rate: 1,
                timestamp: now.timeIntervalSince1970
            )
        } else {
            staged = JXAReader.Snapshot(
                app: "YouTube Music",
                title: "Nights Like This",
                artist: "Kehlani",
                duration: 214,
                elapsed: 34,
                rate: 1,
                timestamp: now.timeIntervalSince1970
            )
        }

        // Remove the synthetic Preview baseline entry before delivering the staged track.
        activity.removeAll { $0.player == "Preview" }
        received(staged)
        readerState = .running
        uiAppeared()
        refreshSummary()
    }

    // MARK: - Health Timer

    private func refreshSummary() {
        // Currently computed properties derive cleanly from state; hook kept for side effects.
    }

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
        if enabled, !hasSeenTrack, quietFor > 25 {
            newHint = "No media session detected yet. Play something in any music app or browser."
        } else {
            newHint = nil
        }
        if newHint != hintMessage {
            hintMessage = newHint
        }
    }
}
