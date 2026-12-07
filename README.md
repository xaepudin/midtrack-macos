# Midtrack

[![CI](https://github.com/xaepudin/midtrack-macos/actions/workflows/ci.yml/badge.svg)](https://github.com/xaepudin/midtrack-macos/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/xaepudin/midtrack-macos?display_name=tag)](https://github.com/xaepudin/midtrack-macos/releases/latest)
[![License: GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-blue.svg)](LICENSE)

**Skip to the good part — automatically.**

Midtrack is a lightweight macOS menu bar utility for radio-style listening. It watches the system Now Playing session across any compatible player — YouTube Music, Spotify, Apple Music, Cog, mpv, or browser tabs — and jumps every new track straight to the moment you choose.

<p>
  <img src="docs/midtrack-window.png" width="64%" alt="Midtrack main window">
  <img src="docs/midtrack-panel.png" width="32%" alt="Midtrack menu bar popover">
</p>

## Requirements & Install

Midtrack requires **macOS 15 (Sequoia) or later**.

1. Download the latest `.dmg` from [Releases](https://github.com/xaepudin/midtrack-macos/releases/latest).
2. Drag **Midtrack** into **Applications** and open it.
3. Complete the brief welcome sheet. Afterward, Midtrack runs quietly in your menu bar whenever the main window is closed.

> **First-launch Gatekeeper note:** Midtrack uses Apple's private `MediaRemote` framework, so it is ad-hoc signed rather than notarized for the App Store. If macOS blocks launch, right-click **Midtrack.app → Open**, or run:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Midtrack.app
> ```

To start automatically when you sign in, open **Settings (`⌘,`) › General** and turn on **Launch Midtrack at login**.

## How It Works

When Midtrack starts (or resumes from pause), whatever is currently playing acts as a **baseline** and is left untouched. From the next track onward, Midtrack jumps each new track according to your rule:

- **Time** — jump to a fixed timestamp (e.g. `1:30`). When guardrails are off, Time mode jumps immediately as soon as the new title appears without waiting for duration metadata.
- **Percent** — land at the same relative position in every track (e.g. `25%`).
- **Random** — pick a fresh spot inside a customizable percentage window using a two-handle range slider (handles can cross freely).

Each mode includes one-click **preset chips** for quick adjustments.

### Menu Bar Popover

Click the waveform mark in the menu bar for fast, everyday control:

- Master **Watching / Paused** switch
- **Now Playing** deck with a **1-click Active / Ignore player chip**, interactive **scrubbable timeline** showing the jump target/window, and **Jump Now**
- Mode switcher, slider, and presets
- Direct links to **Open Midtrack**, **Settings… (`⌘,`)**, and **Quit (`⌘Q`)**

### Main Window

| Section | What it does |
| --- | --- |
| **Overview** | Live scrubbable Now Playing deck, Jump Target & presets, natural-end toggle, and opt-in **Guardrails** |
| **Players** | Detected apps with real macOS icons, intuitive **Active** switches (ON = jump, OFF = ignore), and **Add App…** to pre-ignore apps before they play |
| **Activity** | Live, filterable feed (`All / Jumped / Skipped`) of every jump, baseline, skip reason, and ignored session |

![Midtrack Players section](docs/midtrack-players.png)

### Guardrails

Guardrails live in **Overview** and are off by default. Turn them on to apply:

- **Minimum track length** — skip short clips, intros, jingles, or ads.
- **Maximum jump ceiling** — cap how deep into a song a jump can land so you never drop into the outro.

Live streams and items without duration metadata are never jumped in Percent/Random mode (or in Time mode while guardrails are active).

### Keyboard Shortcuts

| Action | Shortcut |
| --- | --- |
| Pause / Resume Midtrack | `⌘P` |
| Jump Now | `⌘J` |
| Switch to Time / Percent / Random | `⌘1` / `⌘2` / `⌘3` |
| Toggle Guardrails | `⇧⌘G` |
| Settings | `⌘,` |
| Quit Midtrack | `⌘Q` |

## Good to Know

- **Pausing preserves your baseline.** Resuming Midtrack mid-song never yanks the track currently playing.
- **Ignored apps stay out of the way.** Turning a player off in **Players** (or clicking its chip in Now Playing) stops Midtrack from jumping it *and* prevents browser videos from disturbing your music session's baseline.
- **No double jumps.** The same track is not jumped twice within 30 seconds, and manual skips that land past your target are left alone.

## Troubleshooting

- **Menu bar icon hidden:** Menu bar managers (Ice, Bartender) often place newly installed icons in their hidden section. Move Midtrack to *Visible* in your manager's settings.
- **Nothing jumps:** Check **Activity** in the main window — every skip records a plain-English reason (baseline, ignored player, under minimum length, natural-end disabled, etc.).
- **Diagnostics & bug reports:** Open **Settings (`⌘,`) › Diagnostics** to inspect reader and MediaRemote health, open `~/Library/Logs/Midtrack/app.log`, or click **Copy Report** and attach it to a [GitHub issue](https://github.com/xaepudin/midtrack-macos/issues).

## Privacy

Midtrack runs completely locally with zero network code, accounts, or telemetry. It reads Now Playing metadata via Apple-signed `osascript` and sets playback position through `MediaRemote` — audio is never captured or analyzed.

## Uninstall

1. Choose **Quit** from the menu bar popover (`⌘Q`).
2. Delete `/Applications/Midtrack.app`.
3. Optionally remove `~/Library/Preferences/com.xaepudin.midtrack.plist` and `~/Library/Logs/Midtrack/`.

## Development & Docs

- [Architecture & Watcher Rules](docs/architecture.md)
- [Building, Testing & Releases](docs/development.md)
- [Changelog](CHANGELOG.md)

## License

Licensed under **GPL-3.0-only**. See [LICENSE](LICENSE).

Copyright © 2026 Asep Saepudin. Midtrack is an independent project and is not affiliated with Apple, Google, YouTube, Spotify, or any media player vendor.
