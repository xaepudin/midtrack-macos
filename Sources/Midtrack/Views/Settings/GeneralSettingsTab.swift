import SwiftUI

struct GeneralSettingsTab: View {
    @Bindable var model: AppModel
    @State private var confirmReset = false

    var body: some View {
        @Bindable var loginItem = model.loginItem

        Form {
            Section("Startup & Window") {
                Toggle("Launch Midtrack at login", isOn: $loginItem.launchAtLogin)
                    .disabled(!loginItem.isBundledApp)

                if let note = loginItem.statusNote {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Toggle("Open main window on launch", isOn: $model.openWindowOnLaunch)

                Text("Closing the main window removes Midtrack from the Dock and ⌘-Tab while keeping it watching in the menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Playback") {
                Toggle("Jump when track finishes naturally", isOn: $model.settings.seekOnAutoNext)
                Text("When off, Midtrack only jumps tracks you manually skip to.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Setup") {
                HStack {
                    Button("Show Welcome Guide…") {
                        model.requestShowWelcome()
                    }
                    Spacer()
                    Button("Reset Rules to Defaults…", role: .destructive) {
                        confirmReset = true
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: 460)
        .confirmationDialog(
            "Reset jump rules to defaults?",
            isPresented: $confirmReset,
            titleVisibility: .visible
        ) {
            Button("Reset Rules", role: .destructive) {
                model.resetRuleToDefaults()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This resets jump mode, offset, and guardrails to their defaults. Your ignored players list is preserved.")
        }
    }
}
