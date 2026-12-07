import MidtrackKit
import SwiftUI

struct DiagnosticsSettingsTab: View {
    var model: AppModel

    @State private var copiedReport = false
    @State private var showCLI = false

    var body: some View {
        Form {
            Section("System Health") {
                LabeledContent("Now Playing Reader") {
                    StatusPillView(
                        text: model.readerState.label,
                        tint: model.readerState.isHealthy ? .green : .orange
                    )
                }

                LabeledContent("MediaRemote Seek API") {
                    StatusPillView(
                        text: MediaRemote.isAvailable ? "Available" : "Unavailable",
                        tint: MediaRemote.isAvailable ? .green : .red
                    )
                }

                LabeledContent("Active Rule") {
                    Text(SeekLogic.describe(model.settings))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                LabeledContent("Last Jump") {
                    Text(model.lastJumpText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Section("Logs & Support") {
                HStack(spacing: 8) {
                    Button {
                        model.copyDiagnosticReport()
                        copiedReport = true
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            copiedReport = false
                        }
                    } label: {
                        Label(
                            copiedReport ? "Copied Report" : "Copy Report",
                            systemImage: copiedReport ? "checkmark" : "doc.on.doc"
                        )
                    }

                    Button("Open Log") {
                        model.openLog()
                    }

                    Button("Show in Finder") {
                        model.revealLog()
                    }

                    Spacer()

                    Button("Clear Log", role: .destructive) {
                        model.clearLog()
                    }
                }

                Text("Logs contain player names, track titles, and seek decisions — never audio.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                DisclosureGroup("Terminal Self-Check", isExpanded: $showCLI) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Quit Midtrack, then run this command to verify the bundle, reader, seek API, and a live Now Playing snapshot:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("dist/Midtrack.app/Contents/MacOS/Midtrack --check")
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(.vertical, 2)

                        Text(AppLog.url.path)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .textSelection(.enabled)
                    }
                    .padding(.top, 4)
                }
            }
        }
        .formStyle(.grouped)
        .frame(height: 390)
    }
}
