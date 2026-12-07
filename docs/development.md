# Building, Testing & Releases

## Requirements

- **macOS 15 or later**
- Xcode Command Line Tools with **Swift 6**
- Zero third-party Swift packages (offline build)

## Build & Run

```bash
./build.sh            # release build (default) -> dist/Midtrack.app
./build.sh debug      # debug build
open dist/Midtrack.app
```

When building inside a nested sandbox (such as CI runners), pass `MIDTRACK_NO_SWIFT_SANDBOX=1`:

```bash
MIDTRACK_NO_SWIFT_SANDBOX=1 ./build.sh
```

`build.sh` compiles the SwiftPM target, assembles `dist/Midtrack.app` (`Midtrack`, `Info.plist`, `reader.js`, `AppIcon.icns`), and ad-hoc signs the bundle.

## Testing

```bash
swift test --disable-sandbox
```

`Tests/MidtrackKitTests` runs 57 unit tests against a throwaway `UserDefaults` domain without launching `osascript` or calling `MediaRemote`.

## CLI Diagnostics & Off-Screen Renders

The bundled binary exposes development flags that execute before the menu bar UI launches:

```bash
APP="dist/Midtrack.app/Contents/MacOS/Midtrack"

# End-to-end check: bundle, reader.js, MediaRemote seek symbol, and live Now Playing snapshot
"$APP" --check

# Render UI surfaces off-screen for visual inspection and documentation
"$APP" --render-window overview.png --tab overview --appearance dark
"$APP" --render-window players.png  --tab players  --appearance dark
"$APP" --render-window activity.png --tab activity --appearance dark
"$APP" --render-panel  panel.png                   --appearance dark
"$APP" --render-settings settings.png              --appearance dark
"$APP" --render-onboarding welcome.png             --appearance dark
"$APP" --render-menubar-icon glyph.png
```

- `--tab` accepts `overview` (alias `control`), `players`, and `activity`.
- `--appearance` accepts `dark` or `light`.
- Logs are written to `~/Library/Logs/Midtrack/app.log` (rotated to `app.log.1` at 1 MB).

## App Icon

Regenerate `Resources/AppIcon.icns` (requires Python 3 + Pillow):

```bash
python3 scripts/make-icon.py
```

## Release Pipeline

Releases are automated via `.github/workflows/release.yml` on `macos-15` whenever a `v*` tag is pushed.

1. Update `CFBundleShortVersionString` (marketing version) and increment `CFBundleVersion` in `Resources/Info.plist`.
2. Add a release entry to [CHANGELOG.md](../CHANGELOG.md) and merge to `main`.
3. Tag and push (tag must match `v<CFBundleShortVersionString>`):

```bash
git tag -a v2.0.0 -m "Midtrack 2.0.0"
git push origin v2.0.0
```

The release workflow verifies the version match, runs `swift test --disable-sandbox`, executes `scripts/package.sh` to produce `Midtrack-<version>-macos.zip`, `Midtrack-<version>.dmg`, and `SHA256SUMS.txt`, and publishes a GitHub Release with generated notes.

To run the same packaging locally:

```bash
MIDTRACK_NO_SWIFT_SANDBOX=1 ./scripts/package.sh
```
