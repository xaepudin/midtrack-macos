import MidtrackKit
import SwiftUI

struct GeneralSettingsTab: View {
    @Bindable var model: AppModel
    @State private var confirmReset = false

    var body: some View {
        @Bindable var loginItem = model.loginItem

        Form {
            Section("Appearance") {
                Picker("Midtrack Studio Theme", selection: $model.themeMode) {
                    ForEach(ThemeMode.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
                .pickerStyle(.segmented)

                Text("Switch between Precision Audio Light, Signature Studio Dark, or follow macOS appearance.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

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
                Toggle("Also jump on natural track end", isOn: $model.settings.seekOnAutoNext)
                Text("Jump when a song finishes and advances automatically, not just manual skips.")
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
        .frame(height: 610)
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
            Text("This resets global jump mode, target, and guardrails to their defaults. Your players, per-app rules, and A-B loops are preserved.")
        }
    }
}
