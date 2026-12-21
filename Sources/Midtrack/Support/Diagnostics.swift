import AppKit
import Foundation
import MidtrackKit
import SwiftUI

/// CLI diagnostics (`--check`) and off-screen PNG renderers (`--render-*`) for
/// visual verification and documentation screenshots.
enum Diagnostics {
    static func runIfRequested() {
        if let path = value(for: "--render-panel") {
            MainActor.assumeIsolated { renderPanel(to: URL(fileURLWithPath: path)) }
            exit(0)
        }
        if let path = value(for: "--render-window") {
            MainActor.assumeIsolated { renderWindow(to: URL(fileURLWithPath: path)) }
            exit(0)
        }
        if let path = value(for: "--render-loop-editor") {
            MainActor.assumeIsolated { renderLoopEditor(to: URL(fileURLWithPath: path)) }
            exit(0)
        }
        if let path = value(for: "--render-settings") {
            MainActor.assumeIsolated { renderSettings(to: URL(fileURLWithPath: path)) }
            exit(0)
        }
        if let path = value(for: "--render-onboarding") {
            MainActor.assumeIsolated { renderOnboarding(to: URL(fileURLWithPath: path)) }
            exit(0)
        }
        if let path = value(for: "--render-menubar-icon") {
            MainActor.assumeIsolated { renderMenuBarIcon(to: URL(fileURLWithPath: path)) }
            exit(0)
        }
        guard CommandLine.arguments.contains("--check") else { return }
        let report = report()
        print(report.text)
        exit(report.passed ? 0 : 1)
    }

    // MARK: - Off-Screen Renders

    @MainActor
    private static func renderPanel(to url: URL) {
        let model = stagedModel()
        let content = PanelView(model: model, nowPlaying: model.nowPlaying)
        let forcedHeight = value(for: "--height").flatMap(Double.init)
        let root = forcedHeight.map { height in
            AnyView(content.frame(width: 368, height: height, alignment: .top))
        } ?? AnyView(content)
        render(root: root,
               size: CGSize(width: 368, height: forcedHeight ?? 540),
               fitsHeight: forcedHeight == nil,
               styleMask: [.borderless],
               to: url)
    }

    @MainActor
    private static func renderWindow(to url: URL) {
        let model = stagedModel()
        let section = value(for: "--tab").flatMap(MainSection.init(cliName:)) ?? .jump
        let content = MainWindowView(
            model: model,
            nowPlaying: model.nowPlaying,
            suppressWelcome: true,
            initialSection: section
        )
        render(root: AnyView(content),
               size: CGSize(width: 820, height: 700),
               fitsHeight: false,
               styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
               to: url)
    }

    @MainActor
    private static func renderLoopEditor(to url: URL) {
        let model = stagedModel()
        let content = LoopRuleEditorSheet(
            model: model,
            nowPlaying: model.nowPlaying,
            context: .edit(ruleId: "preview-loop-1")
        )
        render(root: AnyView(content),
               size: CGSize(width: 500, height: 670),
               fitsHeight: false,
               styleMask: [.borderless],
               to: url)
    }

    @MainActor
    private static func renderSettings(to url: URL) {
        let model = stagedModel()
        let content = SettingsView(model: model)
        render(root: AnyView(content),
               size: CGSize(width: 500, height: 660),
               fitsHeight: false,
               styleMask: [.titled, .closable],
               to: url)
    }

    @MainActor
    private static func renderOnboarding(to url: URL) {
        let model = stagedModel()
        let content = OnboardingView(model: model)
            .background(MidtrackTheme.canvas)
        render(root: AnyView(content),
               size: CGSize(width: 490, height: 540),
               fitsHeight: true,
               styleMask: [.borderless],
               to: url)
    }

    @MainActor
    private static func stagedModel() -> AppModel {
        let model = AppModel()
        let script = JXAReader.defaultScriptURL()
        let snapshot = FileManager.default.fileExists(atPath: script.path) ? firstSnapshot(script: script) : nil
        model.stageForPreview(snapshot: snapshot)
        return model
    }

    @MainActor
    private static func renderMenuBarIcon(to url: URL) {
        let size = NSSize(width: 180, height: 180)
        let canvas = NSImage(size: size)
        canvas.lockFocus()
        NSColor(calibratedWhite: 0.94, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        MenuBarIcon.image.draw(in: NSRect(x: 18, y: 18, width: 144, height: 144),
                               from: .zero,
                               operation: .sourceOver,
                               fraction: 1)
        canvas.unlockFocus()

        guard let tiff = canvas.tiffRepresentation,
              let representation = NSBitmapImageRep(data: tiff),
              let png = representation.representation(using: .png, properties: [:]) else {
            print("could not render the menu bar icon")
            return
        }
        do {
            try png.write(to: url)
            print("wrote \(url.path) (\(Int(size.width * 2))x\(Int(size.height * 2)))")
        } catch {
            print("could not write \(url.path): \(error.localizedDescription)")
        }
    }

    @MainActor
    private static func render(root: AnyView,
                               size: CGSize,
                               fitsHeight: Bool,
                               styleMask: NSWindow.StyleMask,
                               to url: URL) {
        let app = NSApplication.shared
        let appearance: NSAppearance? = {
            switch value(for: "--appearance") {
            case "dark": return NSAppearance(named: .darkAqua)
            case "light": return NSAppearance(named: .aqua)
            default: return nil
            }
        }()
        if let appearance {
            app.appearance = appearance
        }

        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame,
                              styleMask: styleMask,
                              backing: .buffered,
                              defer: false)
        window.contentView = host
        window.backgroundColor = .windowBackgroundColor
        window.toolbarStyle = .unified
        if let appearance {
            window.appearance = appearance
        }
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))

        if fitsHeight {
            let fitting = host.fittingSize
            if fitting.height > 100 {
                host.frame = NSRect(x: 0, y: 0, width: size.width, height: fitting.height)
                window.setContentSize(host.frame.size)
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            }
        }

        let targetView: NSView = styleMask.contains(.titled)
            ? (window.contentView?.superview ?? host)
            : host
        guard let representation = targetView.bitmapImageRepForCachingDisplay(in: targetView.bounds) else {
            print("could not render \(url.lastPathComponent)")
            return
        }
        targetView.cacheDisplay(in: targetView.bounds, to: representation)
        guard let png = representation.representation(using: .png, properties: [:]) else {
            print("could not encode \(url.lastPathComponent)")
            return
        }
        do {
            try png.write(to: url)
            print("wrote \(url.path) (\(Int(targetView.bounds.width))x\(Int(targetView.bounds.height)))")
        } catch {
            print("could not write \(url.path): \(error.localizedDescription)")
        }
    }

    // MARK: - Self-check

    private static func value(for flag: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static func report() -> (text: String, passed: Bool) {
        let script = JXAReader.defaultScriptURL()
        let scriptExists = FileManager.default.fileExists(atPath: script.path)
        let enabledLoops = Prefs.loopRules.filter(\.enabled).count
        var lines = [
            "Midtrack self-check",
            "  bundle          : \(Bundle.main.bundleIdentifier ?? "-") (\(Bundle.main.bundlePath))",
            "  reader script   : \(script.path)\(scriptExists ? " (found)" : " (MISSING)")",
            "  MediaRemote seek: \(MediaRemote.isAvailable ? "available" : "UNAVAILABLE")",
            "  settings        : \(Prefs.isServiceActive ? "active" : "paused") · \(SeekLogic.describe(.current))\(Prefs.settings.guardrailSummary)"
                + " · auto-next \(Prefs.seekOnAutoNext ? "on" : "off")",
            "  app scope       : \(Prefs.scopeMode.rawValue) (selected: \(Prefs.selectedPlayers.count), excluded: \(Prefs.excludedPlayers.count), custom rules: \(Prefs.playerRules.count))",
            "  A-B loops       : \(Prefs.loopRules.count) total (\(enabledLoops) enabled, feature \(Prefs.loopsEnabled ? "on" : "off"))",
            "  seen players    : \(Prefs.seenPlayers.isEmpty ? "none yet" : Prefs.seenPlayers.joined(separator: ", "))",
            "  log             : \(AppLog.url.path)",
        ]
        var passed = scriptExists && MediaRemote.isAvailable
        if scriptExists {
            if let snapshot = firstSnapshot(script: script) {
                lines.append("  now playing     : \(describe(snapshot))")
            } else {
                lines.append("  now playing     : no snapshot within \(Int(timeout)) s")
                passed = false
            }
        }
        lines.append(passed
            ? "RESULT: PASS — the seek API is reachable and reader.js is producing snapshots."
            : "RESULT: FAIL — see the lines marked above.")
        return (lines.joined(separator: "\n"), passed)
    }

    private static let timeout: TimeInterval = 6

    private static func firstSnapshot(script: URL) -> JXAReader.Snapshot? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", script.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        defer { process.terminate() }

        var buffer = Data()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty {
                Thread.sleep(forTimeInterval: 0.05)
                continue
            }
            buffer.append(chunk)
            if let newline = buffer.firstIndex(of: 0x0A) {
                return JXAReader.parse(Data(buffer[..<newline]))
            }
        }
        return nil
    }

    private static func describe(_ snapshot: JXAReader.Snapshot) -> String {
        guard let title = snapshot.title, !title.isEmpty else {
            return "no session (\(snapshot.app ?? "no player"))"
        }
        let artist = (snapshot.artist?.isEmpty == false) ? " — \(snapshot.artist!)" : ""
        let position = snapshot.duration > 0
            ? "\(SeekLogic.format(snapshot.elapsed)) / \(SeekLogic.format(snapshot.duration))"
            : SeekLogic.format(snapshot.elapsed)
        return "\(snapshot.app ?? "?") · \(title)\(artist) (\(position), rate \(snapshot.rate))"
    }
}
