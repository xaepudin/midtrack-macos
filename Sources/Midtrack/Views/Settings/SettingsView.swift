import SwiftUI

/// Standard macOS Settings scene (`⌘,`) with General and Diagnostics tabs.
struct SettingsView: View {
    var model: AppModel

    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") {
                GeneralSettingsTab(model: model)
            }

            Tab("Diagnostics", systemImage: "stethoscope") {
                DiagnosticsSettingsTab(model: model)
            }
        }
        .frame(width: 500)
        .onAppear {
            model.loginItem.refresh()
        }
    }
}
