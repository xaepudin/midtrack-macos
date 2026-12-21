import Foundation
import os

/// Persisted settings for Midtrack's jump rules, player scope, per-app overrides,
/// A-B loop rules, theme, launch behavior, and last jump.
public enum Prefs {
    public enum Mode: String, CaseIterable, Identifiable, Sendable, Codable {
        case absolute
        case relative
        case random

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .absolute: return "Time"
            case .relative: return "Percent"
            case .random: return "Random"
            }
        }

        public var systemImage: String {
            switch self {
            case .absolute: return "timer"
            case .relative: return "percent"
            case .random: return "shuffle"
            }
        }
    }

    public static let suiteName = "com.xaepudin.midtrack"

    private struct StoreBox: @unchecked Sendable {
        var defaults: UserDefaults
    }

    private static let storeLock = OSAllocatedUnfairLock<StoreBox>(initialState: StoreBox(defaults: {
        // The app's own bundle identifier is already the standard domain; asking
        // UserDefaults for it as a suite is rejected by Foundation.
        if Bundle.main.bundleIdentifier == suiteName { return .standard }
        return UserDefaults(suiteName: suiteName) ?? .standard
    }()))

    /// Swappable so the test suite writes to a throwaway domain instead of the
    /// real preferences of whoever runs the tests.
    static var store: UserDefaults {
        get { storeLock.withLock { $0 }.defaults }
        set {
            let box = StoreBox(defaults: newValue)
            storeLock.withLock { $0 = box }
        }
    }

    /// Copies the preferences of the previous bundle identifier
    /// (`com.asep.midtrack`) into this one on first launch.
    public static func migratePreviousBundleIdentifierIfNeeded() {
        let defaults = store
        let marker = "migratedFromPreviousBundleIdentifier"
        guard !defaults.bool(forKey: marker) else { return }
        defaults.set(true, forKey: marker)
        guard defaults.object(forKey: Key.enabled) == nil else { return }

        let previous = "com.asep.midtrack"
        guard let legacy = UserDefaults(suiteName: previous),
              let domain = legacy.persistentDomain(forName: previous) else { return }
        for (key, value) in domain where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
    }

    /// Guardrail defaults. They only apply while `guardrailsEnabled` is on.
    public static let defaultMinDurationSeconds = 90
    public static let defaultMaxTargetPercent = 80

    private enum Key {
        static let enabled = "enabled"
        static let loopsEnabled = "loopsEnabled"
        static let masterPaused = "masterPaused"
        static let mode = "mode"
        static let absoluteSeconds = "absoluteSeconds"
        static let relativePercent = "relativePercent"
        static let randomMin = "randomMin"
        static let randomMax = "randomMax"
        static let seekOnAutoNext = "seekOnAutoNext"
        static let guardrailsEnabled = "guardrailsEnabled"
        static let minDurationSeconds = "minDurationSeconds"
        static let maxTargetPercent = "maxTargetPercent"
        static let lastJumpTitle = "lastJumpTitle"
        static let lastJumpAt = "lastJumpAt"
        static let appScopeMode = "appScopeMode"
        static let selectedPlayersV2 = "selectedPlayersV2"
        static let ignoredPlayers = "ignoredPlayers"
        static let seenPlayers = "seenPlayers"
        static let playerRuleOverrides = "playerRuleOverrides"
        static let loopRules = "loopRules"
        static let themeMode = "themeMode"
        static let openWindowOnLaunch = "openWindowOnLaunch"
        static let hasCompletedOnboarding = "HasCompletedOnboarding"
    }

    // MARK: - Master & Feature Switches

    /// Auto-jump switch. When off the watcher still tracks track changes so that
    /// re-enabling mid-song does not yank the track that is playing.
    public static var enabled: Bool {
        get { store.object(forKey: Key.enabled) as? Bool ?? true }
        set {
            store.set(newValue, forKey: Key.enabled)
            if newValue { store.set(false, forKey: Key.masterPaused) }
        }
    }

    /// Independent A-B loops master switch (works even when Auto-jump is off).
    public static var loopsEnabled: Bool {
        get { store.object(forKey: Key.loopsEnabled) as? Bool ?? true }
        set {
            store.set(newValue, forKey: Key.loopsEnabled)
            if newValue { store.set(false, forKey: Key.masterPaused) }
        }
    }

    /// Global pause that pauses both Auto-jump and A-B loops without losing their individual toggles.
    public static var masterPaused: Bool {
        get { store.object(forKey: Key.masterPaused) as? Bool ?? false }
        set { store.set(newValue, forKey: Key.masterPaused) }
    }

    /// True when Auto-jump should actively seek on track changes.
    public static var effectiveJumpEnabled: Bool { !masterPaused && enabled }

    /// True when A-B loops should actively monitor and loop matching tracks.
    public static var effectiveLoopsEnabled: Bool { !masterPaused && loopsEnabled }

    /// True when either Auto-jump or A-B loops is on and not globally paused.
    public static var isServiceActive: Bool { !masterPaused && (enabled || loopsEnabled) }

    // MARK: - Global Jump Rule

    public static var mode: Mode {
        get { Mode(rawValue: store.string(forKey: Key.mode) ?? "") ?? .relative }
        set { store.set(newValue.rawValue, forKey: Key.mode) }
    }

    /// Fixed offset from the start of a track, in seconds.
    public static var absoluteSeconds: Int {
        get { integer(Key.absoluteSeconds, fallback: 120, range: 1...7200) }
        set { store.set(clamp(newValue, 1...7200), forKey: Key.absoluteSeconds) }
    }

    /// Fraction of the track to jump to.
    public static var relativePercent: Int {
        get { integer(Key.relativePercent, fallback: 20, range: 1...99) }
        set { store.set(clamp(newValue, 1...99), forKey: Key.relativePercent) }
    }

    /// Window the random mode picks from, as percentages of the track.
    public static var randomMin: Int {
        get { integer(Key.randomMin, fallback: 15, range: 1...99) }
        set { store.set(clamp(newValue, 1...99), forKey: Key.randomMin) }
    }

    public static var randomMax: Int {
        get { integer(Key.randomMax, fallback: 60, range: 1...99) }
        set { store.set(clamp(newValue, 1...99), forKey: Key.randomMax) }
    }

    /// Whether a track that ended by itself is seeked too, or only tracks the
    /// user skipped to.
    public static var seekOnAutoNext: Bool {
        get { store.object(forKey: Key.seekOnAutoNext) as? Bool ?? true }
        set { store.set(newValue, forKey: Key.seekOnAutoNext) }
    }

    /// Whether Min length and Max jump are applied at all. Off by default.
    public static var guardrailsEnabled: Bool {
        get { store.object(forKey: Key.guardrailsEnabled) as? Bool ?? false }
        set { store.set(newValue, forKey: Key.guardrailsEnabled) }
    }

    /// Skip anything shorter than this. 0 turns the guardrail off.
    public static var minDurationSeconds: Int {
        get { integer(Key.minDurationSeconds, fallback: defaultMinDurationSeconds, range: 0...7200) }
        set { store.set(clamp(newValue, 0...7200), forKey: Key.minDurationSeconds) }
    }

    /// Never jump past this percent of a track. 0 turns the guardrail off.
    public static var maxTargetPercent: Int {
        get { integer(Key.maxTargetPercent, fallback: defaultMaxTargetPercent, range: 0...100) }
        set { store.set(clamp(newValue, 0...100), forKey: Key.maxTargetPercent) }
    }

    public static var lastJumpTitle: String? {
        get { store.string(forKey: Key.lastJumpTitle) }
        set { store.set(newValue, forKey: Key.lastJumpTitle) }
    }

    public static var lastJumpAt: Double {
        get { store.object(forKey: Key.lastJumpAt) as? Double ?? 0 }
        set { store.set(newValue, forKey: Key.lastJumpAt) }
    }

    /// Visual appearance preference (System, Light, or Dark).
    public static var themeMode: ThemeMode {
        get { ThemeMode(rawValue: store.string(forKey: Key.themeMode) ?? "") ?? .system }
        set { store.set(newValue.rawValue, forKey: Key.themeMode) }
    }

    /// Whether Midtrack opens its main window on launch after onboarding is done.
    /// Defaults to `false` so it stays quietly in the menu bar.
    public static var openWindowOnLaunch: Bool {
        get { store.object(forKey: Key.openWindowOnLaunch) as? Bool ?? false }
        set { store.set(newValue, forKey: Key.openWindowOnLaunch) }
    }

    public static var hasCompletedOnboarding: Bool {
        get { store.bool(forKey: Key.hasCompletedOnboarding) }
        set { store.set(newValue, forKey: Key.hasCompletedOnboarding) }
    }

    // MARK: - 3-Way App Scope & Players

    /// Active player filtering mode (`all`, `selected`, `excluded`).
    /// If unset and legacy `ignoredPlayers` is non-empty, seamlessly defaults to `.excluded`.
    public static var scopeMode: ScopeMode {
        get {
            if let raw = store.string(forKey: Key.appScopeMode),
               let parsed = ScopeMode(rawValue: raw) {
                return parsed
            }
            return excludedPlayers.isEmpty ? .all : .excluded
        }
        set {
            store.set(newValue.rawValue, forKey: Key.appScopeMode)
        }
    }

    /// Allowlist used when `scopeMode == .selected`.
    public static var selectedPlayers: Set<String> {
        get { Set(store.stringArray(forKey: Key.selectedPlayersV2) ?? []) }
        set { store.set(Array(newValue).sorted(), forKey: Key.selectedPlayersV2) }
    }

    /// Blocklist used when `scopeMode == .excluded` (backed by the existing `ignoredPlayers` key
    /// so upgrades preserve all previously ignored players automatically).
    public static var excludedPlayers: Set<String> {
        get { Set(store.stringArray(forKey: Key.ignoredPlayers) ?? []) }
        set { store.set(Array(newValue).sorted(), forKey: Key.ignoredPlayers) }
    }

    /// Legacy alias for `excludedPlayers`. Setting a non-empty set via this property also
    /// ensures `scopeMode` is `.excluded` if no explicit scope mode has been chosen yet.
    public static var ignoredPlayers: Set<String> {
        get { excludedPlayers }
        set {
            excludedPlayers = newValue
            if store.string(forKey: Key.appScopeMode) == nil {
                // Leave implicit migration intact so empty -> .all, non-empty -> .excluded.
            }
        }
    }

    /// Every player seen holding the now-playing session, most recent first.
    public static var seenPlayers: [String] {
        get { store.stringArray(forKey: Key.seenPlayers) ?? [] }
        set { store.set(Array(newValue.prefix(24)), forKey: Key.seenPlayers) }
    }

    public static func rememberPlayer(_ player: String?) {
        guard let player, !player.isEmpty else { return }
        var players = seenPlayers
        players.removeAll { $0 == player }
        players.insert(player, at: 0)
        seenPlayers = players
    }

    public static func removeSeenPlayer(_ player: String) {
        var players = seenPlayers
        players.removeAll { $0 == player }
        seenPlayers = players
        var excluded = excludedPlayers
        if excluded.remove(player) != nil {
            excludedPlayers = excluded
        }
        var selected = selectedPlayers
        if selected.remove(player) != nil {
            selectedPlayers = selected
        }
        clearPlayerRule(for: player)
    }

    /// Whether `player` is allowed by the active `scopeMode`.
    public static func isPlayerAllowed(_ player: String?) -> Bool {
        AppScope.allows(
            mode: scopeMode,
            selected: selectedPlayers,
            excluded: excludedPlayers,
            player: player
        )
    }

    /// Legacy deny-list check (exact match against `excludedPlayers`).
    public static func ignoresPlayer(_ player: String?) -> Bool {
        guard let player, !player.isEmpty else { return false }
        return excludedPlayers.contains(player)
    }

    // MARK: - Per-App Jump Rules

    public static var playerRules: [String: PlayerRule] {
        get {
            guard let data = store.data(forKey: Key.playerRuleOverrides),
                  let decoded = try? JSONDecoder().decode([String: PlayerRule].self, from: data) else {
                return [:]
            }
            return decoded
        }
        set {
            if newValue.isEmpty {
                store.removeObject(forKey: Key.playerRuleOverrides)
            } else if let data = try? JSONEncoder().encode(newValue) {
                store.set(data, forKey: Key.playerRuleOverrides)
            }
        }
    }

    public static func playerRule(for player: String?) -> PlayerRule? {
        guard let player, !player.isEmpty else { return nil }
        return playerRules[player]
    }

    public static func setPlayerRule(_ rule: PlayerRule, for player: String) {
        guard !player.isEmpty else { return }
        var rules = playerRules
        rules[player] = rule
        playerRules = rules
    }

    public static func clearPlayerRule(for player: String) {
        var rules = playerRules
        if rules.removeValue(forKey: player) != nil {
            playerRules = rules
        }
    }

    /// Effective jump settings for `player`: its custom rule merged onto global guardrails,
    /// or the global default when no custom rule exists.
    public static func configFor(player: String?) -> SeekSettings {
        PlayerRules.effective(global: settings, override: playerRule(for: player))
    }

    // MARK: - A-B Loop Rules

    public static var loopRules: [LoopRule] {
        get {
            guard let data = store.data(forKey: Key.loopRules),
                  let decoded = try? JSONDecoder().decode([LoopRule].self, from: data) else {
                return []
            }
            return decoded
                .filter(LoopRules.isValid)
                .sorted { lhs, rhs in
                    if lhs.createdAt != rhs.createdAt {
                        return lhs.createdAt > rhs.createdAt
                    }
                    return lhs.titleQuery.localizedCaseInsensitiveCompare(rhs.titleQuery) == .orderedAscending
                }
        }
        set {
            let valid = newValue.filter(LoopRules.isValid)
            if valid.isEmpty {
                store.removeObject(forKey: Key.loopRules)
            } else if let data = try? JSONEncoder().encode(valid) {
                store.set(data, forKey: Key.loopRules)
            }
        }
    }

    public static func upsertLoopRule(_ rule: LoopRule) {
        guard LoopRules.isValid(rule) else { return }
        var rules = loopRules
        if let idx = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[idx] = rule
        } else {
            rules.append(rule)
        }
        loopRules = rules
    }

    public static func setLoopRuleEnabled(id: String, enabled: Bool) {
        var rules = loopRules
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        guard rules[idx].enabled != enabled else { return }
        rules[idx].enabled = enabled
        loopRules = rules
    }

    public static func deleteLoopRule(id: String) {
        var rules = loopRules
        rules.removeAll { $0.id == id }
        loopRules = rules
    }

    // MARK: - Global Rule

    public static let defaultSettings = SeekSettings(
        mode: .relative,
        absoluteSeconds: 120,
        relativePercent: 20,
        randomMin: 15,
        randomMax: 60,
        seekOnAutoNext: true,
        guardrailsEnabled: false,
        minDurationSeconds: defaultMinDurationSeconds,
        maxTargetPercent: defaultMaxTargetPercent
    )

    public static var settings: SeekSettings {
        SeekSettings(mode: mode,
                     absoluteSeconds: absoluteSeconds,
                     relativePercent: relativePercent,
                     randomMin: randomMin,
                     randomMax: randomMax,
                     seekOnAutoNext: seekOnAutoNext,
                     guardrailsEnabled: guardrailsEnabled,
                     minDurationSeconds: minDurationSeconds,
                     maxTargetPercent: maxTargetPercent)
    }

    /// Writes only changed fields back to UserDefaults (each clamped on the way).
    public static func save(_ newSettings: SeekSettings) {
        let existing = settings
        if newSettings.mode != existing.mode { mode = newSettings.mode }
        if newSettings.absoluteSeconds != existing.absoluteSeconds { absoluteSeconds = newSettings.absoluteSeconds }
        if newSettings.relativePercent != existing.relativePercent { relativePercent = newSettings.relativePercent }
        if newSettings.randomMin != existing.randomMin { randomMin = newSettings.randomMin }
        if newSettings.randomMax != existing.randomMax { randomMax = newSettings.randomMax }
        if newSettings.seekOnAutoNext != existing.seekOnAutoNext { seekOnAutoNext = newSettings.seekOnAutoNext }
        if newSettings.guardrailsEnabled != existing.guardrailsEnabled { guardrailsEnabled = newSettings.guardrailsEnabled }
        if newSettings.minDurationSeconds != existing.minDurationSeconds { minDurationSeconds = newSettings.minDurationSeconds }
        if newSettings.maxTargetPercent != existing.maxTargetPercent { maxTargetPercent = newSettings.maxTargetPercent }
    }

    public static func resetRuleToDefaults() {
        save(defaultSettings)
    }

    // MARK: - Helpers

    private static let retiredKeys = ["playerScope", "selectedPlayers", "playerRules"]

    public static func forgetRetiredKeys() {
        let defaults = store
        for key in retiredKeys where defaults.object(forKey: key) != nil {
            defaults.removeObject(forKey: key)
        }
    }

    private static func integer(_ key: String, fallback: Int, range: ClosedRange<Int>) -> Int {
        guard let stored = store.object(forKey: key) as? Int else { return fallback }
        return clamp(stored, range)
    }
}
