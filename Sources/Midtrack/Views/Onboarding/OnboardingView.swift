import AppKit
import SwiftUI

/// Concise first-run welcome sheet shown once over the main window.
struct OnboardingView: View {
    @Bindable var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var loginItem = model.loginItem

        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 60, height: 60)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Welcome to Midtrack")
                        .font(.title.bold())
                    Text("Skip to the good part — automatically.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                OnboardingRow(
                    icon: "menubar.rectangle",
                    tint: .accentColor,
                    title: "Lives in your menu bar",
                    detail: "Control playback jumps anytime from the waveform icon. Closing this window keeps Midtrack running quietly."
                )

                Divider()

                OnboardingRow(
                    icon: "forward.end.fill",
                    tint: .orange,
                    title: "Starts from the next track",
                    detail: "The song already playing acts as a baseline. Every track after it jumps to your chosen time, percent, or random window."
                )

                Divider()

                OnboardingRow(
                    icon: "lock.shield.fill",
                    tint: .green,
                    title: "Private and on-device",
                    detail: "Reads only macOS Now Playing metadata — no microphone access, no audio capture, and no network traffic."
                )
            }
            .midtrackCard(padding: 16)

            if loginItem.isBundledApp {
                Toggle("Launch Midtrack automatically at login", isOn: $loginItem.launchAtLogin)
                    .toggleStyle(.checkbox)
                    .font(.callout)
            }

            HStack {
                Text("Uses macOS MediaRemote; no extra drivers installed.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                Spacer()

                Button("Get Started") {
                    model.completeOnboarding()
                    dismiss()
                    DockVisibility.focusMainWindow()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(26)
        .frame(width: 490)
        .onAppear {
            model.loginItem.refresh()
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

private struct OnboardingRow: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(
                    tint.opacity(0.14),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
