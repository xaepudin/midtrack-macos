import AppKit
import Foundation

/// Controls whether Midtrack appears in the Dock and ⌘-Tab.
///
/// Midtrack runs as a menu bar accessory whenever no main window is open.
/// Opening the main window promotes it to `.regular` so it appears in the Dock
/// and ⌘-Tab; closing the window returns it to `.accessory` while watching continues.
@MainActor
enum DockVisibility {
    static let mainWindowID = "main"

    static func applyAtLaunch() {
        NSApp.setActivationPolicy(.accessory)
    }

    static func showForWindow() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
    }

    static func hideAfterWindow() {
        if NSApp.activationPolicy() != .accessory {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    static func focusMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = mainWindow {
            window.makeKeyAndOrderFront(nil)
        }
    }

    static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == mainWindowID }
    }
}

/// Keeps the menu bar agent alive when the last window closes, handles Dock/Spotlight
/// reopens, and shuts down the reader cleanly on termination.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var onReopen: (() -> Void)?
    var onWillTerminate: (() -> Void)?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            onReopen?()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        onWillTerminate?()
    }
}
