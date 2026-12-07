# Architecture & Watcher Rules

Midtrack is a zero-dependency Swift 6 macOS app split into a headless logic library (`MidtrackKit`) and a native SwiftUI shell (`Midtrack`).

```text
MediaRemote (read) ──▶ osascript (reader.js) ──▶ JXAReader ──▶ Watcher ──▶ MRMediaRemoteSetElapsedTime
  push + burst poll         Apple-signed         Sendable       rules             (private API)
```

## Module Map

```text
Sources/MidtrackKit/           Headless engine (Swift 6 strict concurrency, Sendable)
  AppLog.swift                 Async utility-queue logger with 1 MB rotation
  JXAReader.swift              Lock-safe osascript child lifecycle, Codable Snapshot, crash backoff
  MediaRemote.swift            Dynamic lookup for MRMediaRemoteSetElapsedTime
  Preferences.swift            Thread-safe UserDefaults persistence (rules, ignore list, launch prefs)
  SeekLogic.swift              SeekSettings, SeekPresets, target math, formatting
  Watcher.swift                Track-change state machine, dedup, position ownership, seek dispatch
  WatcherEvent.swift           Structured WatcherEvent, SkipReason, JumpEligibility, ActivityEntry

Sources/Midtrack/              Native macOS SwiftUI (@Observable, @MainActor)
  App/                         MidtrackApp, AppDelegate, AppModel, NowPlayingState,
                               AppIconCache, LoginItemController (SMAppService)
  Views/Components/            TrackTimelineView, PercentRangeSlider, JumpRuleEditor,
                               PlayerRowView, StatusPillView, SurfaceStyles
  Views/MenuBar/               MenuBarIcon, compact 352pt PanelView
  Views/MainWindow/            NavigationSplitView MainWindowView, OverviewView,
                               PlayersView, ActivityView
  Views/Settings/              Native Settings scene (General + Diagnostics tabs)
  Views/Onboarding/            First-run OnboardingView sheet
  Views/About/                 Compact AboutView window
  Support/                     Diagnostics (--check and off-screen PNG renders)

reader.js                      Persistent JXA reader bundled into Contents/Resources/
Tests/MidtrackKitTests/        Unit test suite covering SeekLogic, Prefs, JXAReader, AppLog, Watcher
```

## Reading & Seeking via MediaRemote

Recent macOS versions restrict the **read** side of `MediaRemote.framework` to Apple-signed binaries. Midtrack runs `reader.js` under `/usr/bin/osascript` (Apple-signed), which writes one JSON snapshot per line to stdout:

1. **Push notifications:** `reader.js` binds and calls `MRMediaRemoteRegisterForNowPlayingNotifications` on the main dispatch queue, observing info, application, playback-queue, and play-state notifications.
2. **Run-loop wakeups & transition burst polling:** Instead of blocking in JXA `delay()`, `reader.js` pumps `NSRunLoop.runModeBeforeDate` so push notifications wake it in milliseconds. Polling runs at **40 ms** around track transitions (last 3 s of a track, first 3 s of a new track, waiting for duration, brief Chrome session gaps, or 2.5 s after a notification), relaxing to **120 ms** mid-song and **400 ms** (with a 1 s heartbeat) when idle.
3. **Resilient process management:** `JXAReader` decodes snapshots with `JSONDecoder`, redirects child `stderr` to `FileHandle.nullDevice`, protects lifecycle state with `OSAllocatedUnfairLock`, stops cleanly on `stop()`/`deinit`, and uses capped exponential backoff (`1s → 10s`) if `osascript` exits unexpectedly.
4. **Seeking:** `MediaRemote.seek(to:)` resolves `MRMediaRemoteSetElapsedTime` via `dlopen`/`dlsym` and writes the target offset directly from the app process.

## Watcher Decision Rules

`Watcher` is timer-free and UI-free with injectable closures (`seek`, `settings`, `isEnabled`, `ignoresPlayer`, `now`, `recordJump`), emitting structured `WatcherEvent` values for UI summaries, the Activity feed, and `AppLog`.

- **Baseline:** The first track seen after launch (or after ≥4.5 s of wall-clock silence) is recorded as the baseline and never jumped. Pausing Midtrack keeps tracking changes so resuming never yanks the active song.
- **Metadata repost absorption:** Players often publish a title before artist or corrected duration. A repost with the same title within 3 s of the baseline is absorbed rather than treated as a new track; similarly, an empty-artist track that was just jumped absorbs its full-artist repost inside the dedup window.
- **Player deny-list:** Ignored players are skipped completely and never disturb the baseline, preventing browser videos from making an underlying music session look like a brand-new track when focus returns.
- **Instant Time mode:** In fixed **Time** mode with no duration-dependent guardrails active, `Watcher` seeks immediately on track change without waiting for duration metadata (~550 ms faster on streaming players like YouTube Music). In Percent/Random modes — or when Min length / Max jump guardrails are enabled — `Watcher` waits until `duration > 1` arrives.
- **Natural end & position ownership:** A previous track within 3 s of its duration is flagged `autoNext` (gated by `seekOnAutoNext`). For manual skips, if the reported position genuinely belongs to the new track and is already >5 s past the target, Midtrack leaves it alone instead of pulling playback backward.
- **Dedup:** The same track identity (`title|artist`) is not automatically jumped twice within 30 s.
- **Jump Now & Scrubbing:** `jumpEligibility(for:)` computes readiness upfront for toolbar/popover controls. `jumpNow(_:)` bypasses dedup and min-length limits while respecting pause state, ignored players, unknown length (when duration is required), and max-jump ceiling. `seekManual(to:snapshot:)` supports interactive timeline scrubbing.

## UI State, Concurrency & Energy

- Both `AppModel` and `NowPlayingState` are `@Observable @MainActor`. Because `@Observable` tracks property-level dependencies, `MenuBarLabel` (reading only `model.enabled`) is never invalidated by live playback ticks.
- `NowPlayingState` is updated only while at least one UI surface (`PanelView` or `MainWindowView`) is visible and receives `model.settings` directly with zero `UserDefaults` reads per tick.
- `AppLog` writes on a private serial utility `DispatchQueue` and rotates `app.log` → `app.log.1` at 1 MB.
- `DockVisibility` tracks the main window by its SwiftUI scene identifier (`"main"`), switching between `.regular` (Dock + ⌘-Tab while open) and `.accessory` (menu bar agent when closed).
