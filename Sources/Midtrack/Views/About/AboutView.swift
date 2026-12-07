import AppKit
import SwiftUI

/// Compact macOS About window opened from Midtrack › About Midtrack.
struct AboutView: View {
    let version: String
    let build: String

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 80, height: 80)
                .accessibilityHidden(true)

            VStack(spacing: 3) {
                Text("Midtrack")
                    .font(.title2.bold())
                Text("Version \(version) (\(build))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("Skip to the good part — automatically.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Divider()
                .padding(.vertical, 4)

            HStack(spacing: 16) {
                Link("GitHub", destination: URL(string: "https://github.com/xaepudin/midtrack-macos")!)
                Link("Issues", destination: URL(string: "https://github.com/xaepudin/midtrack-macos/issues")!)
                Link("GPL-3.0", destination: URL(string: "https://www.gnu.org/licenses/gpl-3.0.html")!)
            }
            .font(.callout)

            Text("Copyright © 2026 Asep Saepudin.\nFree software under GPL-3.0-only.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(width: 320)
    }
}
