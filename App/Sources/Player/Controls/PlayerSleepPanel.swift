import SwiftUI
import AniworldKit

/// Choices of the sleep timer.
struct PlayerSleepPanel: View {
    let vm: PlayerViewModel
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            PlayerPanelHeader(title: "Schlaf-Timer", subtitle: vm.sleepTimer.map { "Läuft: \($0.longText)" }, onClose: onClose)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(SleepTimer.choices(standard: vm.standardSleepMode), id: \.self) { mode in
                        PlayerChoiceRow(title: mode == vm.standardSleepMode ? "\(mode.title) (Standard)" : mode.title, selected: vm.sleepTimer?.mode == mode) {
                            vm.setSleepTimer(mode)
                            onClose()
                        }
                    }
                    if vm.sleepTimer != nil {
                        PlayerChoiceRow(title: "Ausschalten", selected: false) {
                            vm.setSleepTimer(nil)
                            onClose()
                        }
                    }
                    Text("Danach pausiert die Wiedergabe, auch auf dem Fernseher. Gezählt wird nur, solange die Folge läuft. Den Standard änderst du in den Einstellungen unter „Wiedergabe & Intro“.")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                        .padding(.top, 6)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 20)
            }
        }
    }
}

extension SleepTimer.Mode {
    var title: String {
        switch self {
        case .endOfEpisode: "Nach dieser Folge"
        case .minutes(let minutes): "\(minutes) Minuten"
        }
    }
}

extension SleepTimer {
    var longText: String { mode == .endOfEpisode ? "bis zum Ende der Folge" : "noch \(shortText)" }
}
