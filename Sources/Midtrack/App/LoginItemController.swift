import Foundation
import Observation
import ServiceManagement

/// Manages Midtrack's Launch at Login registration via `SMAppService.mainApp`.
@Observable
@MainActor
final class LoginItemController {
    private(set) var isEnabled = false
    private(set) var statusNote: String?

    var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    var launchAtLogin: Bool {
        get { isEnabled }
        set { setEnabled(newValue) }
    }

    init() {
        refresh()
    }

    func refresh() {
        guard isBundledApp else {
            isEnabled = false
            statusNote = "Available when running from Midtrack.app."
            return
        }
        switch SMAppService.mainApp.status {
        case .enabled:
            isEnabled = true
            statusNote = nil
        case .requiresApproval:
            isEnabled = true
            statusNote = "Approval required in System Settings › General › Login Items."
        case .notRegistered:
            isEnabled = false
            statusNote = nil
        case .notFound:
            isEnabled = false
            statusNote = "Move Midtrack.app to Applications to enable Launch at Login."
        @unknown default:
            isEnabled = false
            statusNote = nil
        }
    }

    func setEnabled(_ enabled: Bool) {
        guard isBundledApp else {
            refresh()
            return
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refresh()
        } catch {
            refresh()
            statusNote = "Could not update login item: \(error.localizedDescription)"
        }
    }
}
