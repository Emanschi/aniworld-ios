import SwiftUI
import UniformTypeIdentifiers

/// Settings page "Synchronisierung".
struct SyncSettingsSection: View {
    @Environment(LibrarySyncService.self) private var sync
    @State private var showPicker = false
    @State private var showWebDav = false
    @State private var confirmDisable = false

    private var statusText: String {
        if !sync.isConfigured { return "Nicht eingerichtet" }
        if let error = sync.lastError { return "Fehler: \(error)" }
        if sync.isSyncing { return "Synchronisiere …" }
        if let last = sync.lastSyncAt { return "Zuletzt synchronisiert \(SyncFormat.relative(last))" }
        return "Noch nicht synchronisiert"
    }

    private var targetText: String {
        switch sync.target {
        case .webDav(let host, let folder): return folder.isEmpty ? host : "\(host)/\(folder)"
        case .folder: return "Ordner"
        case nil: return ""
        }
    }

    var body: some View {
        Section("Synchronisierung") {
            row("Status", "arrow.triangle.2.circlepath", statusText, isError: sync.lastError != nil)
            if sync.isConfigured {
                row("Speicher", "externaldrive", targetText)
            }
            ForEach(sync.devices) { device in
                row(device.name.isEmpty ? "Unbekanntes Gerät" : device.name, "iphone", SyncFormat.relative(device.writtenAt))
            }
            if sync.unreadableFiles > 0 {
                Text("Die Daten von \(sync.unreadableFiles == 1 ? "einem Gerät" : "\(sync.unreadableFiles) Geräten") waren nicht lesbar. Aktualisiere dort die App und öffne sie einmal.")
                    .font(.footnote)
                    .foregroundStyle(Color.orange)
            }
            if sync.isConfigured {
                Button("Jetzt synchronisieren") { sync.syncNow() }
                    .disabled(sync.isSyncing)
            }
        }
        targetSection
        SyncFileSection()
    }

    private var targetSection: some View {
        Section {
            Button("iCloud Drive oder anderer Ordner") { showPicker = true }
                .sheet(isPresented: $showPicker) {
                    FolderPicker(onPick: { url in
                        showPicker = false
                        sync.configure(pickedFolder: url)
                    }, onCancel: {
                        showPicker = false
                    })
                    .ignoresSafeArea()
                }
            Button("Eigener Online-Speicher (WebDAV)") { showWebDav = true }
                .sheet(isPresented: $showWebDav) { WebDavSetupView() }
            if sync.isConfigured {
                Button("Synchronisierung deaktivieren", role: .destructive) { confirmDisable = true }
                    .confirmationDialog("Synchronisierung deaktivieren?", isPresented: $confirmDisable,
                                        titleVisibility: .visible) {
                        Button("Deaktivieren", role: .destructive) { sync.disable() }
                        Button("Abbrechen", role: .cancel) {}
                    } message: {
                        Text("Die Daten auf diesem Gerät und im Speicher bleiben erhalten; es wird nur nicht mehr abgeglichen.")
                    }
            }
        } header: {
            Text(sync.isConfigured ? "Speicher wechseln" : "Speicher wählen")
        } footer: {
            Text("**Nur iPhone und iPad:** Wähle auf jedem Gerät denselben Ordner in iCloud Drive, z. B. „AniWorld“ (der oberste iCloud-Drive-Ordner selbst geht nicht).\n\n**Auch Android:** Verbinde alle Geräte mit demselben Online-Speicher, der WebDAV kann, z. B. Nextcloud. Google Drive kann das nicht.\n\n**Wechseln** geht jederzeit, deine Daten bleiben erhalten und ziehen mit um. Stell danach auch deine anderen Geräte um.\n\nAbgeglichen werden Favoriten, Verlauf, Fortschritt, Sprachen, Statistik, eigene Intro-Zeiten und die Einstellungen. Anmeldung, Download-Ordner und geladene Folgen bleiben pro Gerät.")
        }
    }

    private func row(_ title: String, _ icon: String, _ value: String, isError: Bool = false) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text(value)
                .font(.footnote)
                .foregroundStyle(isError ? Color.red : Theme.textSecondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// Backup as a file: by hand between devices, also without any shared storage.
private struct SyncFileSection: View {
    @Environment(LibrarySyncService.self) private var sync
    @State private var exportFile: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var confirmRestore = false

    private var fileName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return "AniWorld-\(f.string(from: Date()))"
    }

    var body: some View {
        Section {
            Button("Daten in Datei speichern") {
                do {
                    exportFile = BackupDocument(data: try sync.exportData())
                    showExporter = true
                } catch {
                    sync.notice = "Die Datei konnte nicht erstellt werden."
                }
            }
            .fileExporter(isPresented: $showExporter, document: exportFile, contentType: .json,
                          defaultFilename: fileName) { result in
                exportFile = nil
                switch result {
                case .success: sync.notice = "Deine Daten wurden gespeichert."
                case .failure: sync.notice = "Die Datei konnte nicht gespeichert werden."
                }
            }
            Button("Daten aus Datei übernehmen") { showImporter = true }
                // Some storages report JSON files with another type.
                .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json, .data]) { result in
                    guard case .success(let url) = result else { return }
                    Task {
                        // The file dialog has to be gone before a question can appear.
                        try? await Task.sleep(for: .milliseconds(600))
                        await sync.importFile(url)
                    }
                }
            if let backupAt = sync.lastBackupAt {
                Button("Letzte Sicherung wiederherstellen (\(SyncFormat.relative(backupAt)))") { confirmRestore = true }
                    .confirmationDialog("Letzte Sicherung wiederherstellen?", isPresented: $confirmRestore,
                                        titleVisibility: .visible) {
                        Button("Wiederherstellen", role: .destructive) { _ = sync.restoreLastBackup() }
                        Button("Abbrechen", role: .cancel) {}
                    } message: {
                        Text("Favoriten, Verlauf, Fortschritt und Intro-Zeiten dieses Geräts werden auf den Stand der Sicherung gesetzt und gelten danach auch für deine anderen Geräte. Der jetzige Stand wird vorher gesichert.")
                    }
            }
        } header: {
            Text("Von Hand übertragen")
        } footer: {
            Text("Geht ohne gemeinsamen Speicher, auch zwischen iPhone und Android: Datei speichern, verschicken und auf dem anderen Gerät übernehmen. Dabei werden beide Stände zusammengeführt.")
        }
    }
}

private struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private enum SyncFormat {
    static func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
