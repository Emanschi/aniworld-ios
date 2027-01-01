import SwiftUI
import AniworldKit

/// Language and hoster selection, sleep timer and the intro editor.
struct PlayerOptionsPanel: View {
    let vm: PlayerViewModel
    let onClose: () -> Void
    let onOpen: (PlayerPanel) -> Void

    var body: some View {
        VStack(spacing: 0) {
            PlayerPanelHeader(title: "Optionen", subtitle: nil, onClose: onClose)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("Schlaf-Timer")
                    link(vm.sleepTimer?.longText ?? "Aus", icon: "moon.zzz.fill") { onOpen(.sleep) }
                    if !vm.availableLanguages.isEmpty {
                        sectionTitle("Sprache")
                        ForEach(vm.availableLanguages, id: \.self) { language in
                            PlayerChoiceRow(
                                title: language.displayName,
                                selected: language == vm.currentLanguage
                            ) {
                                vm.switchLanguage(language)
                                onClose()
                            }
                        }
                    }
                    if !vm.availableHosters.isEmpty {
                        sectionTitle("Hoster")
                        ForEach(vm.availableHosters, id: \.self) { name in
                            PlayerChoiceRow(
                                title: name,
                                selected: name == vm.currentHoster
                            ) {
                                vm.switchHoster(name)
                                onClose()
                            }
                        }
                    }
                    if vm.hasDownload {
                        sectionTitle("Quelle")
                        PlayerChoiceRow(title: "Download abspielen", selected: vm.isOfflinePlayback) {
                            vm.playFromDownload(true)
                            onClose()
                        }
                        PlayerChoiceRow(title: "Online streamen", selected: !vm.isOfflinePlayback) {
                            vm.playFromDownload(false)
                            onClose()
                        }
                    }
                    if vm.availableLanguages.isEmpty && vm.availableHosters.isEmpty {
                        sectionTitle("Sprache & Hoster")
                        Text(vm.isOfflinePlayback
                             ? "Die Folge läuft als Download. Wähle „Online streamen“, um Sprache oder Hoster zu wechseln."
                             : "Für diese Folge gibt es gerade keine Auswahl.")
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    sectionTitle("Intro")
                    link("Intro bearbeiten", icon: "scissors") { onOpen(.introEditor) }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 20)
            }
        }
    }

    private func link(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text(title)
                    .font(.system(.body, design: .rounded).weight(.medium))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.surfaceHigh.opacity(0.6))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(.caption, design: .rounded).weight(.bold))
            .foregroundStyle(Theme.textTertiary)
            .padding(.top, 8)
            .padding(.horizontal, 4)
    }
}
