import SwiftUI
import AniworldKit

/// Panels beside the player (speed, episodes, language & hoster, intro editor, sleep timer).
enum PlayerPanel: Hashable {
    case speed
    case episodes
    case options
    case introEditor
    case sleep
}

/// Where an open panel sits: on the right with the player moved to the left of it, or below the player
/// when the screen is narrow (portrait).
struct PlayerPanelLayout: Equatable {
    /// Space the panel takes; the player gets the rest.
    var width: CGFloat = 0
    var height: CGFloat = 0
    var isBelow: Bool { height > 0 }

    static func layout(for size: CGSize) -> PlayerPanelLayout {
        if size.width > size.height {
            return PlayerPanelLayout(width: min(360, max(size.width * 0.5, 300)))
        }
        return PlayerPanelLayout(height: size.height * 0.62)
    }
}

/// The opaque panel for the selected kind. The player keeps its own controls next to it.
struct PlayerPanelHost: View {
    let panel: PlayerPanel
    let vm: PlayerViewModel
    let layout: PlayerPanelLayout
    let onClose: () -> Void
    let onOpen: (PlayerPanel) -> Void

    var body: some View {
        panelBody
            .frame(width: layout.isBelow ? nil : layout.width, height: layout.isBelow ? layout.height : nil)
            .frame(maxWidth: layout.isBelow ? .infinity : nil, maxHeight: layout.isBelow ? nil : .infinity)
            .background(Theme.surface.ignoresSafeArea())
            .overlay(alignment: layout.isBelow ? .top : .leading) {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: layout.isBelow ? nil : 1, height: layout.isBelow ? 1 : nil)
                    .ignoresSafeArea()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: layout.isBelow ? .bottom : .trailing)
            .transition(.move(edge: layout.isBelow ? .bottom : .trailing))
    }

    @ViewBuilder
    private var panelBody: some View {
        switch panel {
        case .speed:
            PlayerSpeedPanel(vm: vm, onClose: onClose)
        case .episodes:
            PlayerEpisodePanel(vm: vm, onClose: onClose)
        case .options:
            PlayerOptionsPanel(vm: vm, onClose: onClose, onOpen: onOpen)
        case .introEditor:
            PlayerIntroEditorPanel(vm: vm, onClose: onClose)
        case .sleep:
            PlayerSleepPanel(vm: vm, onClose: onClose)
        }
    }
}

/// Title row with a close button, shared by all panels.
struct PlayerPanelHeader: View {
    let title: String
    var subtitle: String?
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppFont.sectionTitle)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Theme.surfaceHigh))
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Schließen")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }
}

/// One selectable row with an optional checkmark.
struct PlayerChoiceRow: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.system(.body, design: .rounded).weight(selected ? .bold : .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.18) : Theme.surfaceHigh.opacity(0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Theme.accent.opacity(0.7) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
