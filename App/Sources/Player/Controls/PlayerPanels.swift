import SwiftUI
import AniworldKit

/// Side panels that slide in from the right (speed, episodes, language & hoster).
enum PlayerPanel: Hashable {
    case speed
    case episodes
    case options
    case introEditor
}

/// Dimmed backdrop plus the panel for the selected kind.
struct PlayerPanelHost: View {
    let panel: PlayerPanel
    let vm: PlayerViewModel
    let onClose: () -> Void
    let onOpen: (PlayerPanel) -> Void

    var body: some View {
        ZStack(alignment: .trailing) {
            // Lighter dim for the intro editor so the frame stays readable while setting times.
            Color.black.opacity(panel == .introEditor ? 0.2 : 0.45)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { onClose() }
                .transition(.opacity)
            // Play/pause and seeking stay available in the free area left of the panel
            // (only when there is room for it, i.e. not in a narrow portrait layout).
            GeometryReader { geo in
                if geo.size.width - 360 >= 260 {
                    HStack(spacing: 0) {
                        PlayerPanelMiniControls(vm: vm, fineSteps: panel == .introEditor)
                            .frame(maxWidth: .infinity)
                        Color.clear
                            .frame(width: 360)
                            .allowsHitTesting(false)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
            .transition(.opacity)
            panelBody
                .frame(width: 360)
                .frame(maxHeight: .infinity)
                .background(Theme.surface.opacity(0.97).ignoresSafeArea())
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 1)
                        .ignoresSafeArea()
                }
                .transition(.move(edge: .trailing))
        }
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
        }
    }
}

/// Compact transport controls shown left of an open panel: play/pause and ±10 s, plus ±1 s
/// steps in the intro editor so start and end times can be set exactly.
struct PlayerPanelMiniControls: View {
    let vm: PlayerViewModel
    let fineSteps: Bool

    var body: some View {
        VStack(spacing: 12) {
            Text("\(PlayerFormat.time(vm.position)) / \(PlayerFormat.time(vm.duration))")
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.9))
            HStack(spacing: 10) {
                if fineSteps {
                    stepButton("gobackward", label: "1 Sekunde zurück", text: "−1") { vm.seek(by: -1) }
                }
                stepButton("gobackward.10", label: "10 Sekunden zurück") { vm.seek(by: -10) }
                Button {
                    vm.togglePlayPause()
                } label: {
                    Image(systemName: vm.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 22, weight: .bold))
                        .frame(width: 54, height: 54)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(vm.isPaused ? "Abspielen" : "Pause")
                stepButton("goforward.10", label: "10 Sekunden vor") { vm.seek(by: 10) }
                if fineSteps {
                    stepButton("goforward", label: "1 Sekunde vor", text: "+1") { vm.seek(by: 1) }
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.black.opacity(0.35)))
    }

    private func stepButton(_ systemName: String, label: String, text: String? = nil,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let text {
                    Text(text).font(.system(size: 15, weight: .bold, design: .rounded))
                } else {
                    Image(systemName: systemName).font(.system(size: 18, weight: .semibold))
                }
            }
            .frame(width: 42, height: 42)
            .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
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
