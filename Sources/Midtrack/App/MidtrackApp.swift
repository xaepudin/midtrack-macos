import AppKit
import MidtrackKit
import SwiftUI

@main
struct MidtrackApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model: AppModel
    private let forceShowMain = CommandLine.arguments.contains("--show-main")

    init() {
        Prefs.migratePreviousBundleIdentifierIfNeeded()
        Diagnostics.runIfRequested()

        let appModel = AppModel()
        _model = State(initialValue: appModel)

        let shouldForceMain = CommandLine.arguments.contains("--show-main")

        NotificationCenter.default.addObserver(
            forName: NSApplication.didFinishLaunchingNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                guard !launchHandled else { return }
                launchHandled = true

                DockVisibility.applyAtLaunch()
                appModel.start()

                if !appModel.hasCompletedOnboarding || appModel.openWindowOnLaunch || shouldForceMain {
                    appModel.requestOpenMainWindow()
                }
            }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model, nowPlaying: model.nowPlaying)
        } label: {
            MenuBarLabel(model: model, appDelegate: appDelegate)
        }
        .menuBarExtraStyle(.window)

        Window("Midtrack", id: DockVisibility.mainWindowID) {
            MainWindowView(
                model: model,
                nowPlaying: model.nowPlaying,
                suppressWelcome: forceShowMain
            )
        }
        .defaultSize(width: 820, height: 700)
        .defaultPosition(.center)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
        .defaultLaunchBehavior(.suppressed)
        .commands {
            appCommands
        }

        Settings {
            SettingsView(model: model)
        }

        Window("About Midtrack", id: "about") {
            AboutView(version: model.appVersion, build: model.appBuild)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultPosition(.center)
        .defaultLaunchBehavior(.suppressed)
    }

    @CommandsBuilder
    private var appCommands: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Midtrack") {
                model.requestOpenAboutWindow()
            }
        }

        CommandGroup(replacing: .appTermination) {
            Button("Quit Midtrack") {
                model.quit()
            }
            .keyboardShortcut("q", modifiers: .command)
        }

        CommandMenu("Controls") {
            Button(model.isServiceActive ? "Pause Midtrack" : "Resume Midtrack") {
                model.toggleGlobalActive()
            }
            .keyboardShortcut("p", modifiers: .command)

            Button(model.nowPlaying.isLoopingNow ? "Jump to A" : "Jump Now") {
                model.jumpNow()
            }
            .keyboardShortcut("j", modifiers: .command)
            .disabled(!model.nowPlaying.eligibility.isReady)

            Button("Restart Track (0:00)") {
                model.restartTrack()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!model.nowPlaying.hasTrack)

            Button("New A-B Loop…") {
                model.openNewLoopEditor()
            }
            .keyboardShortcut("l", modifiers: .command)

            Divider()

            Button(model.enabled ? "Turn Auto-Jump Off" : "Turn Auto-Jump On") {
                model.toggleAutoJump()
            }
            .keyboardShortcut("j", modifiers: [.command, .shift])

            Button(model.loopsEnabled ? "Turn A-B Loops Off" : "Turn A-B Loops On") {
                model.toggleLoopsEnabled()
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])

            Divider()

            Button("Time Mode") { model.setMode(.absolute) }
                .keyboardShortcut("1", modifiers: .command)
            Button("Percent Mode") { model.setMode(.relative) }
                .keyboardShortcut("2", modifiers: .command)
            Button("Random Mode") { model.setMode(.random) }
                .keyboardShortcut("3", modifiers: .command)

            Divider()

            Button(model.settings.guardrailsEnabled ? "Disable Guardrails" : "Enable Guardrails") {
                model.toggleGuardrails()
            }
            .keyboardShortcut("g", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .help) {
            Button("Midtrack on GitHub") {
                if let url = URL(string: "https://github.com/xaepudin/midtrack-macos") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("Report an Issue") {
                if let url = URL(string: "https://github.com/xaepudin/midtrack-macos/issues") {
                    NSWorkspace.shared.open(url)
                }
            }
            Divider()
            Button("Open Log File") {
                model.openLog()
            }
        }
    }
}

/// Isolated menu bar status item view: reads only `model.isServiceActive` and window triggers
/// so high-frequency `NowPlayingState` updates never re-render the menu bar scene.
private struct MenuBarLabel: View {
    let model: AppModel
    let appDelegate: AppDelegate

    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(nsImage: MenuBarIcon.image)
            .renderingMode(.template)
            .opacity(model.isServiceActive ? 1 : 0.42)
            .accessibilityLabel("Midtrack")
            .accessibilityValue(model.isServiceActive ? "Active" : "Paused")
            .accessibilityHint("Opens the Midtrack controls")
            .onAppear {
                let targetModel = model
                appDelegate.onReopen = { [weak targetModel] in
                    targetModel?.requestOpenMainWindow()
                }
                appDelegate.onWillTerminate = { [weak targetModel] in
                    targetModel?.shutdown()
                }
            }
            .onChange(of: model.openMainWindowTrigger) { _, _ in
                openWindow(id: DockVisibility.mainWindowID)
                NSApp.activate(ignoringOtherApps: true)
            }
            .onChange(of: model.openAboutWindowTrigger) { _, _ in
                openWindow(id: "about")
                NSApp.activate(ignoringOtherApps: true)
            }
    }
}

@MainActor
private var launchHandled = false
