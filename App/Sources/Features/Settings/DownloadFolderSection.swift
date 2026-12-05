import SwiftUI

/// Settings section "Download-Ordner": pick / change the local folder, move existing downloads into it.
struct DownloadFolderSection: View {
    @Environment(DownloadManager.self) private var downloads
    @State private var showPicker = false
    @State private var pickError: String?
    @State private var confirmRemove = false

    private var statusText: String {
        switch downloads.folderState {
        case .notChosen: return "Nicht festgelegt"
        case .ready: return downloads.folderName ?? "Ausgewählt"
        case .unavailable: return "Nicht erreichbar"
        }
    }

    var body: some View {
        Section {
            HStack {
                Label("Ordner", systemImage: "folder")
                Spacer()
                Text(statusText)
                    .font(.footnote)
                    .foregroundStyle(downloads.folderState == .unavailable ? Color.red : Theme.textSecondary)
                    .multilineTextAlignment(.trailing)
            }

            Button(downloads.folderState == .notChosen ? "Ordner wählen" : "Ordner ändern") {
                showPicker = true
            }
            .sheet(isPresented: $showPicker) {
                FolderPicker(onPick: { url in
                    showPicker = false
                    pickError = downloads.setFolder(url)
                }, onCancel: {
                    showPicker = false
                })
                .ignoresSafeArea()
            }

            if downloads.folderState == .ready {
                if downloads.containerRecordCount > 0 {
                    Button {
                        downloads.moveExistingToFolder()
                    } label: {
                        if downloads.isMovingToFolder {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Downloads werden verschoben …")
                            }
                        } else {
                            Text("Vorhandene Downloads in den Ordner verschieben (\(downloads.containerRecordCount))")
                        }
                    }
                    .disabled(downloads.isMovingToFolder)
                }
                Button("Ordner neu einlesen") { downloads.rescanFolder() }
                    .disabled(downloads.isScanningFolder)
                Button("Ordner nicht mehr verwenden", role: .destructive) { confirmRemove = true }
            }

            if let message = pickError ?? downloads.folderMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(downloads.folderState == .ready && pickError == nil
                                     ? Theme.textSecondary : Color.red)
            }
        } header: {
            Text("Download-Ordner")
        } footer: {
            Text("Ohne eigenen Ordner liegen Downloads im Speicher der App und gehen verloren, wenn die App neu installiert oder über einen anderen Sideload-Dienst ersetzt wird. Wähle einen Ordner unter „Auf meinem iPhone“ (nicht iCloud Drive): Die App legt dort „AniWorld Downloads“ an und erkennt vorhandene Downloads nach einer Neuinstallation automatisch wieder.")
        }
        .confirmationDialog("Ordner nicht mehr verwenden?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Nicht mehr verwenden", role: .destructive) {
                pickError = nil
                downloads.removeFolder()
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Die Dateien im Ordner bleiben erhalten, erscheinen aber nicht mehr in der App, bis du den Ordner erneut wählst.")
        }
    }
}

/// Hint card for the downloads screen while no usable download folder is set.
struct DownloadFolderHint: View {
    @Environment(DownloadManager.self) private var downloads
    @State private var showPicker = false
    @State private var pickError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color.orange)
                Text(hintText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let pickError {
                Text(pickError)
                    .font(.footnote)
                    .foregroundStyle(Color.red)
            }
            Button("Download-Ordner wählen") { showPicker = true }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.bordered)
                .sheet(isPresented: $showPicker) {
                    FolderPicker(onPick: { url in
                        showPicker = false
                        pickError = downloads.setFolder(url)
                    }, onCancel: {
                        showPicker = false
                    })
                    .ignoresSafeArea()
                }
        }
    }

    private var hintText: String {
        if downloads.folderState == .unavailable {
            return downloads.folderMessage ?? "Der Download-Ordner ist nicht erreichbar. Bitte wähle ihn erneut."
        }
        return "Downloads liegen im Speicher der App und können verloren gehen, wenn du die App neu installierst. Wähle einen Ordner auf deinem Gerät, damit sie erhalten bleiben."
    }
}

/// One-time, skippable sheet that asks for the download folder (shown on a fresh install).
struct DownloadFolderPromptView: View {
    @Environment(DownloadManager.self) private var downloads
    @State private var showPicker = false
    @State private var errorText: String?

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 22) {
                Spacer(minLength: 12)
                Image(systemName: "folder.fill.badge.plus")
                    .font(.system(size: 64))
                    .foregroundStyle(Theme.accentGradient)
                Text("Download-Ordner festlegen")
                    .font(AppFont.display(28))
                    .multilineTextAlignment(.center)
                Text("Damit deine Downloads eine Neuinstallation der App überstehen, speichert die App sie in einem Ordner deiner Wahl. Hast du schon einen Ordner mit Downloads, wähle ihn einfach erneut: Die App erkennt sie automatisch wieder.")
                    .font(.body)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)

                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "1.circle.fill").foregroundStyle(Theme.accent)
                    Text("Wähle im nächsten Schritt einen Ordner unter „Auf meinem iPhone“ bzw. „Auf meinem iPad“ (nicht iCloud Drive) und tippe auf „Öffnen“. Du kannst das auch später in den Einstellungen tun.")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.surface))

                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(Color.red)
                        .multilineTextAlignment(.center)
                }

                Spacer(minLength: 12)

                Button {
                    showPicker = true
                } label: {
                    Text("Ordner wählen").frame(maxWidth: .infinity)
                }
                .buttonStyle(AccentButtonStyle())

                Button("Später") { downloads.dismissFolderPrompt() }
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.bottom, 8)
            }
            .padding(.horizontal, Theme.screenPadding)
            .padding(.top, 24)
        }
        .sheet(isPresented: $showPicker) {
            FolderPicker(onPick: { url in
                showPicker = false
                errorText = downloads.setFolder(url)
            }, onCancel: {
                showPicker = false
            })
            .ignoresSafeArea()
        }
    }
}
