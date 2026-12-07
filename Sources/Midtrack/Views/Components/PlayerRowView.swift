import SwiftUI

/// One player row with real macOS app icon, live playing indicator, and intuitive
/// Active switch (ON = Midtrack jumps this player, OFF = Ignored).
struct PlayerRowView: View {
    @Bindable var model: AppModel
    let player: String

    @State private var isHovering = false

    private var isActive: Bool { model.isPlayerActive(player) }
    private var isPlayingNow: Bool { model.activePlayer == player }

    var body: some View {
        HStack(spacing: 12) {
            PlayerIconView(playerName: player, size: 28)
                .opacity(isActive ? 1 : 0.5)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(player)
                        .font(.body.weight(.medium))
                        .foregroundStyle(isActive ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if isPlayingNow {
                        StatusPillView(text: "Playing now", tint: .green)
                    }
                }

                Text(isActive ? "Active · tracks are jumped automatically" : "Ignored · tracks and sessions left untouched")
                    .font(.caption)
                    .foregroundStyle(isActive ? Color.secondary : Color.orange)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Toggle("Enable \(player)", isOn: $model[playerActive: player])
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(isActive
                      ? "Turn off to ignore tracks from \(player)."
                      : "Turn on to jump tracks from \(player).")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovering ? Color.primary.opacity(0.04) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .contextMenu {
            Button(isActive ? "Ignore \(player)" : "Enable \(player)") {
                model.togglePlayerActive(player)
            }
            Divider()
            Button("Remove from List", role: .destructive) {
                model.removePlayer(player)
            }
        }
    }
}
