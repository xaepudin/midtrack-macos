# Changelog

## 2.0.0 — 2026-12-07

Major UI/UX revamp, new features, lower jump latency, and Swift 6 architecture overhaul.

### Added
- **Native macOS `NavigationSplitView` main window** with **Overview**, **Players**, and **Activity** sections plus a unified toolbar (`Running`/`Paused` toggle and `Jump Now`).
- **Standard macOS Settings window (`⌘,`)** with **General** (native **Launch at Login** via `SMAppService`, **Open main window on launch**, natural-end playback toggle, and reset to defaults) and **Diagnostics** (live system health, copyable support report with confirmation feedback, log actions).
- **Dedicated About window** and full native macOS menu bar commands (**Controls** menu with `⌘P`, `⌘J`, `⌘1`/`⌘2`/`⌘3`, `⇧⌘G`, plus **Help** links).
- **Interactive scrubbable track timeline** with cohesive amber jump markers/windows and hover seek previews.
- **One-click Jump Target presets** for Time, Percent, and Random modes.
- **Live Activity history feed** with `All / Jumped / Skipped` filters and plain-English decision summaries.
- **Real macOS app icons** in Players and Now Playing, **1-click Active/Ignore player chip** in Now Playing, **Add App…** picker to pre-ignore apps, and **Clear Inactive History**.

### Changed
- **Compact `352pt` menu bar popover** focused on Now Playing, quick player ignore, Jump Target + presets, and footer links (removing cluttered `(i)` popovers, raw debug strings, and the full player list from the popover).
- **Intuitive player toggles:** switches now read **ON = Active / OFF = Ignored** while preserving existing `ignoredPlayers` preferences.
- **Lower jump latency:** `reader.js` now registers real MediaRemote push notifications via `MRMediaRemoteRegisterForNowPlayingNotifications`, pumps `NSRunLoop` instead of blocking in `delay()`, and uses 40 ms transition burst polling. Fixed **Time** mode jumps immediately when guardrails are off without waiting for duration metadata.
- **Swift 6 strict concurrency & `@Observable`:** upgraded `Package.swift` to Swift 6 mode, migrated UI state to `@Observable @MainActor`, hardened `JXAReader` with lock-safe lifecycle and crash backoff, switched `Watcher` silence reset to wall-clock time, moved `AppLog` to async background I/O with 1 MB rotation, and modularized the UI into feature folders.
- Consolidated documentation into `README.md`, `docs/architecture.md`, and `docs/development.md`.

## 1.0.1 — 2026-11-01

### Fixed
- The status header in the panel and main window now shows the real app icon
  instead of an SF Symbol that read as play/pause.
- The menu bar mark fills more of its template, narrowing the empty space to
  its left and right.
- The menu bar panel is pinned to its ideal content height so it cannot keep
  extra vertical slack when its content changes.

## 1.0.0 — 2026-10-30

First Midtrack release: **Skip to the good part — automatically.**

### Added
- A conventional main window with **Control**, **Players**, **Diagnostics**,
  **Settings**, and **About** tabs, alongside the menu bar panel.
- A first-run welcome sheet, a Dock icon while a window is open, and a menu bar
  item that returns to accessory mode when the window closes.
- A **Players to ignore** tab with a plain-language ticked/unticked legend and
  the active player marked.
- An **Enable guardrails** switch, off by default. While off, Min length and Max
  jump are ignored and their sliders are locked; turning it on applies both.
- A two-handle **Random window** slider for Random mode, replacing the separate
  From and To sliders. The handles may cross one another; the window is always
  the ordered range between them.
- A diagnostics page with live status, log access, a copyable report, and the
  `--check` command.
- A monochrome template version of the app mark for the menu bar, dimmed while
  paused.
- `--render-window`, `--render-panel`, `--render-onboarding`,
  `--render-menubar-icon`, and `--tab` for reviewing layouts off-screen.
- A generated app icon (`scripts/make-icon.py`): a teal waveform bisected by an
  orange midpoint marker.
- GPL-3.0-only licensing, an end-user README, technical documentation under
  `docs/`, and GitHub Actions CI plus a tag-driven release workflow with ZIP,
  DMG, and checksums.

### Changed
- Rebuilt the panel and controls in the visual language of Konvolusi: card
  surfaces, section headers, ⓘ popovers, monospaced values, and shared controls
  between the panel and the window.
- The bundle identifier is **`com.xaepudin.midtrack`**; existing Midtrack
  defaults are copied once from `com.asep.midtrack`.
- The status line now calls the master switch **Running/Paused** rather than
  on/off, matching the Start/Pause button.
- The panel is 420 pt wide and shows the **Players to ignore** list directly.
  Guardrails and Settings stay in the main window, and the panel footer has only
  **Open Midtrack** and **Quit Midtrack**.

### Fixed
- Slider values snap while the track stays continuous, so macOS no longer draws
  a tick mark for every integer.
- Preferences no longer ask `UserDefaults` for the app's own bundle identifier
  as a suite (which Foundation rejects).
