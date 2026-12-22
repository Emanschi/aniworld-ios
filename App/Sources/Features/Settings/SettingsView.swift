import SwiftUI
import AniworldKit

/// Overview; the switches themselves are on the pages behind it.
struct SettingsView: View {
    @Environment(AniworldAuthStore.self) private var auth
    @Environment(SettingsStore.self) private var settings
    @Environment(DownloadManager.self) private var downloads
    @Environment(LibrarySyncService.self) private var sync
    @Environment(SideloadReminderScheduler.self) private var sideload
    @AppStorage(TutorialGate.replayKey) private var replayTutorial = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    row("AniWorld-Konto", "person.crop.circle.fill", .indigo, value: auth.isSignedIn ? "Angemeldet" : nil) {
                        AniworldAccountSection()
                    }
                }
                Section("Schauen") {
                    row("Wiedergabe & Intro", "play.fill", Theme.accent) { PlaybackSection() }
                    row("Sprache & Hoster", "globe", .blue, value: settings.languagePriority.first?.shortName,
                        editable: true) { PrioritySection() }
                    row("Qualität & mobile Daten", "antenna.radiowaves.left.and.right", .green) { MobileDataSection() }
                    row("Chromecast", "tv", .teal) { CastSettingsSection() }
                }
                Section("Downloads & Daten") {
                    row("Downloads", "arrow.down", .orange, value: DownloadFormat.bytes(downloads.totalBytes)) {
                        RefillSettingsSection()
                        DownloadsSettingsSection()
                        DownloadFolderSection()
                    }
                    row("Synchronisierung", "icloud.fill", .cyan, value: sync.isConfigured ? "An" : "Aus") { SyncSection() }
                    row("Statistik & Verlauf", "chart.bar.fill", Theme.accentPink) { DataSection() }
                }
                Section("App") {
                    row("Mitteilungen", "bell.fill", .red) { NotificationsSection() }
                    if sideload.expiresAt != nil {
                        row("Sideload-Erinnerung", "calendar.badge.clock", .brown,
                            value: settings.sideloadReminder ? "An" : "Aus") { SideloadReminderSection() }
                    }
                    row("Updates & Neuigkeiten", "sparkles", .purple, value: AppVersion.version) {
                        UpdatesSettingsSection()
                    }
                    Button { replayTutorial = true } label: {
                        SettingsRowLabel(title: "Tutorial ansehen", icon: "graduationcap.fill", color: .mint)
                    }
                    row("Info & Lizenzen", "info", .gray) { InfoSection() }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("Einstellungen")
        }
    }

    private func row<Content: View>(_ title: String, _ icon: String, _ color: Color, value: String? = nil,
                                    editable: Bool = false,
                                    @ViewBuilder content: @escaping () -> Content) -> some View {
        NavigationLink {
            SettingsPage(title: title, editable: editable, content: content)
        } label: {
            SettingsRowLabel(title: title, icon: icon, color: color, value: value)
        }
    }
}

private struct SettingsRowLabel: View {
    let title: String
    let icon: String
    let color: Color
    var value: String?

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 29, height: 29)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(color))
            Text(title)
                .foregroundStyle(.white)
                .lineLimit(1)
            Spacer(minLength: 6)
            if let value {
                Text(value)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }
}

/// One page of the settings with the look of the overview.
private struct SettingsPage<Content: View>: View {
    let title: String
    let editable: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        Form { content() }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if editable {
                    ToolbarItem(placement: .topBarTrailing) { EditButton() }
                }
            }
    }
}

// MARK: Data

private struct DataSection: View {
    @Environment(LibraryStore.self) private var library
    @Environment(WatchStatsStore.self) private var stats
    @State private var confirmResetStats = false
    @State private var confirmClearHistory = false
    @State private var confirmReset = false

    var body: some View {
        Section {
            NavigationLink {
                StatsView()
            } label: {
                Label("Statistiken ansehen", systemImage: "chart.bar.xaxis")
            }
        }
        Section("Löschen") {
            Button("Verlauf löschen", role: .destructive) { confirmClearHistory = true }
                .confirmationDialog("Gesamten Verlauf löschen?", isPresented: $confirmClearHistory, titleVisibility: .visible) {
                    Button("Verlauf löschen", role: .destructive) { library.clearHistory() }
                    Button("Abbrechen", role: .cancel) {}
                }
            Button("Statistik zurücksetzen", role: .destructive) { confirmResetStats = true }
                .confirmationDialog("Statistik zurücksetzen?", isPresented: $confirmResetStats, titleVisibility: .visible) {
                    Button("Statistik zurücksetzen", role: .destructive) { stats.reset() }
                    Button("Abbrechen", role: .cancel) {}
                } message: {
                    Text("Alle gespeicherten Statistiken werden gelöscht, auch auf deinen anderen Geräten (bei aktivem iCloud-Sync).")
                }
            Button("Alles zurücksetzen", role: .destructive) { confirmReset = true }
                .confirmationDialog("Alles zurücksetzen?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Alles zurücksetzen", role: .destructive) { library.resetAll() }
                    Button("Abbrechen", role: .cancel) {}
                } message: {
                    Text("Favoriten, Verlauf, Fortschritt und eigene Intro-Zeiten werden unwiderruflich gelöscht.")
                }
        }
    }
}

// MARK: Refill

private struct RefillSettingsSection: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(DownloadManager.self) private var downloads

    var body: some View {
        @Bindable var settings = settings
        Section {
            Picker("Automatisch nachladen", selection: $settings.refillMode) {
                ForEach(RefillMode.allCases) { Text($0.title).tag($0) }
            }
            if settings.refillMode != .off {
                Stepper(value: $settings.refillCount, in: 1...10) {
                    HStack {
                        Text("Folgen bereithalten")
                        Spacer()
                        Text("\(settings.refillCount)").foregroundStyle(Theme.textSecondary)
                    }
                }
                ForEach(downloads.refill.activeSeries) { series in
                    HStack {
                        Label(series.title, systemImage: "arrow.triangle.2.circlepath").lineLimit(1)
                        Spacer()
                        Button("Beenden") { downloads.refill.deactivate(series.slug) }
                            .font(.footnote)
                            .buttonStyle(.borderless)
                    }
                }
            }
        } header: {
            Text("Nachladen")
        } footer: {
            Text("Hält von einer Serie immer die nächsten Folgen bereit: Hast du eine gesehen, wird sie gelöscht und die nächste im WLAN geladen. „Pro Serie fragen“ fragt, wenn du viele Folgen auf einmal lädst. „Immer“ gilt für jede Serie, von der du etwas herunterlädst.")
        }
    }
}

// MARK: AniWorld Account

private struct AniworldAccountSection: View {
    @Environment(AniworldAuthStore.self) private var auth
    @State private var showLogin = false

    var body: some View {
        Section {
            HStack {
                Label(
                    "Status",
                    systemImage: auth.isSignedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle"
                )
                Spacer()
                Text(auth.isSignedIn ? "Angemeldet" : "Nicht angemeldet")
                    .font(.footnote)
                    .foregroundStyle(auth.isSignedIn ? Theme.success : Theme.textSecondary)
            }
            if auth.isSignedIn {
                Button("Abmelden", role: .destructive) {
                    Task { await auth.signOut() }
                }
            } else {
                Button("Bei aniworld.to anmelden") {
                    showLogin = true
                }
                .sheet(isPresented: $showLogin) {
                    AniworldLoginSheet()
                }
            }
        } header: {
            Text("AniWorld-Konto")
        } footer: {
            Text("Optional: Solange Streams und Downloads bei dir ohne Anmeldung funktionieren, brauchst du kein Konto. Verlangt aniworld.to eine Sicherheitsprüfung, lassen sich Streams und Downloads mit einem kostenlosen Konto direkt ohne Prüfung abrufen.")
        }
    }
}

// MARK: Sync

private struct SyncSection: View {
    @Environment(LibrarySyncService.self) private var sync
    @State private var showPicker = false
    @State private var confirmRestore = false

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private var statusText: String {
        if !sync.isConfigured { return "Nicht eingerichtet" }
        if let error = sync.lastError { return "Fehler: \(error)" }
        if sync.isSyncing { return "Synchronisiere …" }
        if let last = sync.lastSyncAt { return "Zuletzt synchronisiert \(relative(last))" }
        return "Noch nicht synchronisiert"
    }

    var body: some View {
        Section {
            HStack {
                Label("Status", systemImage: "icloud")
                Spacer()
                Text(statusText)
                    .font(.footnote)
                    .foregroundStyle(sync.lastError == nil ? Theme.textSecondary : Color.red)
                    .multilineTextAlignment(.trailing)
            }
            ForEach(sync.devices) { device in
                HStack {
                    Label(device.name.isEmpty ? "Unbekanntes Gerät" : device.name, systemImage: "iphone")
                    Spacer()
                    Text(relative(device.writtenAt)).font(.footnote).foregroundStyle(Theme.textSecondary)
                }
            }
            Button(sync.isConfigured ? "Ordner ändern" : "iCloud-Ordner wählen") { showPicker = true }
                .sheet(isPresented: $showPicker) {
                    FolderPicker(onPick: { url in
                        showPicker = false
                        sync.configure(pickedFolder: url)
                    }, onCancel: {
                        showPicker = false
                    })
                    .ignoresSafeArea()
                }
            if sync.isConfigured {
                Button("Jetzt synchronisieren") { sync.syncNow() }
                    .disabled(sync.isSyncing)
                Button("Synchronisierung deaktivieren", role: .destructive) { sync.disable() }
            }
            if let backupAt = sync.lastBackupAt {
                Button("Letzte Sicherung wiederherstellen (\(relative(backupAt)))") { confirmRestore = true }
                    .confirmationDialog("Letzte Sicherung wiederherstellen?", isPresented: $confirmRestore,
                                        titleVisibility: .visible) {
                        Button("Wiederherstellen", role: .destructive) { _ = sync.restoreLastBackup() }
                        Button("Abbrechen", role: .cancel) {}
                    } message: {
                        Text("Favoriten, Verlauf, Fortschritt und Intro-Zeiten dieses Geräts werden auf den Stand der Sicherung gesetzt und gelten danach auch für deine anderen Geräte. Der jetzige Stand wird vorher gesichert.")
                    }
            }
        } header: {
            Text("Synchronisierung")
        } footer: {
            Text("Die Daten liegen in einem versteckten Unterordner „.aniworld-sync“ des gewählten Ordners. Wähle auf jedem Gerät denselben Ordner in iCloud Drive (z. B. „AniWorld“; der oberste iCloud-Drive-Ordner selbst geht nicht); danach werden Favoriten, Verlauf, Fortschritt, Sprachen und eigene Intro-Zeiten automatisch abgeglichen.")
        }
    }
}

// MARK: Priorities

private struct PrioritySection: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Section {
            ForEach(settings.languagePriority, id: \.self) { language in
                Label(language.displayName, systemImage: "globe")
            }
            .onMove { source, destination in
                settings.languagePriority.move(fromOffsets: source, toOffset: destination)
            }
        } header: {
            Text("Sprachpriorität")
        } footer: {
            Text("Tippe oben auf „Bearbeiten“, um die Reihenfolge zu ändern. Die oberste Sprache wird bevorzugt.")
        }

        Section {
            ForEach(settings.hosterPriority, id: \.self) { hoster in
                Label(hoster, systemImage: "server.rack")
            }
            .onMove { source, destination in
                settings.hosterPriority.move(fromOffsets: source, toOffset: destination)
            }
        } header: {
            Text("Hosterpriorität")
        } footer: {
            Text("Fällt ein Hoster aus, wird automatisch der nächste versucht.")
        }
    }
}

// MARK: Playback

private struct PlaybackSection: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Section {
            Toggle("Nächste Folge automatisch abspielen", isOn: $settings.autoplayNext)
                .tint(Theme.accent)
            Stepper(value: $settings.autoplayCountdown, in: 3...20) {
                HStack {
                    Text("Countdown")
                    Spacer()
                    Text("\(settings.autoplayCountdown) s").foregroundStyle(Theme.textSecondary)
                }
            }
            Toggle("Intro & Outro überspringen", isOn: $settings.enableSkipDetection)
                .tint(Theme.accent)
            if settings.enableSkipDetection {
                Toggle("Intro automatisch überspringen", isOn: $settings.autoSkipIntro)
                    .tint(Theme.accent)
                    .padding(.leading, 12)
                Toggle("Outro automatisch überspringen", isOn: $settings.autoSkipEnding)
                    .tint(Theme.accent)
                    .padding(.leading, 12)
                if settings.autoplayNext {
                    Toggle("Nach dem Outro direkt zur nächsten Folge", isOn: $settings.autoNextOnOutro)
                        .tint(Theme.accent)
                        .padding(.leading, 12)
                }
            }
            Stepper(value: $settings.introSkipSeconds, in: 30...150, step: 5) {
                HStack {
                    Text("Manueller Intro-Sprung")
                    Spacer()
                    Text("\(settings.introSkipSeconds) s").foregroundStyle(Theme.textSecondary)
                }
            }
            NavigationLink {
                CustomSkipListView()
            } label: {
                Label("Eigene Intro-Zeiten", systemImage: "scissors")
            }
            Toggle("Streams prüfen", isOn: $settings.verifyStreams)
                .tint(Theme.accent)
        } header: {
            Text("Wiedergabe")
        } footer: {
            Text("Blendet bei Intro und Outro einen Sprung-Button ein. Die Zeiten legst du selbst fest – im Player für eine Folge oder die ganze Staffel („Eigene Intro-Zeiten“); sie bleiben auf deinem Gerät bzw. in deinem iCloud-Sync. Ohne eigene Zeiten wird der manuelle Sprung verwendet. „Streams prüfen“ testet vor dem Start, ob die Videosegmente erreichbar sind.")
        }
    }
}

// MARK: Mobile Daten

private struct MobileDataSection: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Section {
            Picker("Streaming im WLAN", selection: $settings.streamQualityWiFi) {
                ForEach(StreamQuality.allCases) { quality in
                    Text("\(quality.title) · \(quality.dataPerHourText)").tag(quality)
                }
            }
            Picker("Streaming über mobile Daten", selection: $settings.streamQualityCellular) {
                ForEach(StreamQuality.allCases) { quality in
                    Text("\(quality.title) · \(quality.dataPerHourText)").tag(quality)
                }
            }
            Toggle("Warnen bei mobilen Daten", isOn: $settings.warnOnCellularStreaming)
                .tint(Theme.accent)
            Toggle("Nur im WLAN herunterladen", isOn: $settings.downloadOnlyOnWiFi)
                .tint(Theme.accent)
        } header: {
            Text("Mobile Daten")
        } footer: {
            Text("Begrenzt die Streaming-Qualität, getrennt für WLAN und mobile Daten; die Umschaltung greift auch während der Wiedergabe. Das Limit wirkt nur bei Streams mit mehreren Qualitätsstufen (HLS). Bei einigen Hostern gibt es nur eine Qualität (MP4), dort lässt sich der Datenverbrauch nicht begrenzen. Die GB-Angaben sind Richtwerte. Ist „Nur im WLAN herunterladen“ aus, fragt die App vor Downloads über mobile Daten nach und bietet „Später im WLAN laden“ an.")
        }
    }
}

// MARK: Fernseher

private struct CastSettingsSection: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Section {
            TextField("Eigene Empfänger-App-ID", text: $settings.castReceiverAppID)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .font(.system(.body, design: .monospaced))
        } header: {
            Text("Fernseher (Chromecast)")
        } footer: {
            Text("Optional. Mit der App-ID deines eigenen Empfängers erscheint der Player auf dem Fernseher im AniWorld-Design. Ohne App-ID wird der Standard-Player von Google verwendet. Ist der eigene Empfänger nicht erreichbar, springt die App automatisch auf den Standard-Player zurück.")
        }
    }
}

// MARK: Notifications

/// Erinnerung, bevor die Signatur der App endet und iOS sie nicht mehr öffnet.
private struct SideloadReminderSection: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(EpisodeWatcher.self) private var watcher
    @Environment(SideloadReminderScheduler.self) private var reminder
    @State private var confirmRenewed = false

    var body: some View {
        // Ohne Ablaufdatum (z. B. dauerhaft signiert) gibt es nichts zu erinnern.
        if let end = reminder.expiresAt {
            Section {
                HStack {
                    Text("App läuft ab")
                    Spacer()
                    Text(reminder.isDateOutdated ? "Unbekannt" : SideloadReminderScheduler.format(end))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.trailing)
                }
                Toggle("Vorher erinnern", isOn: Binding<Bool>(
                    get: { settings.sideloadReminder },
                    set: { newValue in
                        settings.sideloadReminder = newValue
                        Task {
                            if newValue { _ = await watcher.requestAuthorization() }
                            await reminder.reschedule()
                        }
                    }
                ))
                .tint(Theme.accent)
                if settings.sideloadReminder {
                    Picker("Erinnerung", selection: Binding<Int>(
                        get: { settings.sideloadReminderDays },
                        set: { days in
                            settings.sideloadReminderDays = days
                            Task { await reminder.reschedule() }
                        }
                    )) {
                        ForEach(1...7, id: \.self) { days in
                            Text(days == 1 ? "1 Tag vorher" : "\(days) Tage vorher").tag(days)
                        }
                    }
                    if watcher.authorizationStatus == .denied {
                        Text("Mitteilungen sind für AniWorld in den iOS-Einstellungen ausgeschaltet.")
                            .font(.footnote)
                            .foregroundStyle(Color.red)
                    }
                }
                Button("Gerade in AltStore/SideStore erneuert") { confirmRenewed = true }
                    .confirmationDialog("App gerade erneuert?", isPresented: $confirmRenewed, titleVisibility: .visible) {
                        Button("Ja, gerade erneuert") { reminder.markRenewed() }
                        Button("Abbrechen", role: .cancel) {}
                    } message: {
                        Text("Die Laufzeit zählt dann ab jetzt neu.")
                    }
            } header: {
                Text("Sideload")
            } footer: {
                Text(reminder.isDateOutdated
                     ? "Die App wurde ohne Neuinstallation erneuert, deshalb kennt sie das neue Ablaufdatum nicht. Tippe nach dem nächsten Erneuern auf den Knopf, damit die Erinnerung stimmt."
                     : "Per Sideload installierte Apps öffnet iOS nur eine begrenzte Zeit (mit kostenloser Apple-ID 7 Tage). Installierst du die App neu, erkennt sie das Datum selbst. Beim Erneuern in AltStore oder SideStore bleibt das alte Datum stehen; tippe dann auf den Knopf.")
            }
        }
    }
}

private struct NotificationsSection: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(EpisodeWatcher.self) private var watcher
    @Environment(StreakReminderScheduler.self) private var streakReminders
    @Environment(\.openURL) private var openURL

    /// Bindet die Minuten ab Mitternacht an einen DatePicker (nur Uhrzeit).
    private var reminderTime: Binding<Date> {
        Binding<Date>(
            get: {
                let minutes = settings.streakReminderMinutes
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0,
                                             of: Date()) ?? Date()
            },
            set: { date in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
                settings.streakReminderMinutes = (comps.hour ?? 19) * 60 + (comps.minute ?? 0)
                streakReminders.scheduleSoon()
            }
        )
    }

    private var lastCheckText: String {
        guard let date = watcher.lastCheckAt else { return "Noch nie" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    private var isDenied: Bool { watcher.authorizationStatus == .denied }

    var body: some View {
        @Bindable var settings = settings
        Section {
            Toggle("Neue Folgen meiner Favoriten", isOn: Binding<Bool>(
                get: { settings.notifyNewEpisodes },
                set: { newValue in
                    if newValue {
                        settings.notifyNewEpisodes = true
                        Task {
                            let granted: Bool = await watcher.requestAuthorization()
                            if granted { await watcher.checkNow() }
                        }
                    } else {
                        settings.notifyNewEpisodes = false
                    }
                }
            ))
            .tint(Theme.accent)
            Toggle("Neue App-Version", isOn: $settings.notifyAppUpdates)
                .tint(Theme.accent)
            Toggle("Streak-Erinnerung", isOn: Binding<Bool>(
                get: { settings.streakReminders },
                set: { newValue in
                    settings.streakReminders = newValue
                    Task {
                        if newValue { _ = await watcher.requestAuthorization() }
                        await streakReminders.reschedule()
                    }
                }
            ))
            .tint(Theme.accent)
            if settings.streakReminders {
                DatePicker("Uhrzeit", selection: reminderTime, displayedComponents: .hourAndMinute)
            }
            if (settings.notifyNewEpisodes || settings.notifyAppUpdates || settings.streakReminders) && isDenied {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Mitteilungen sind für AniWorld in den iOS-Einstellungen ausgeschaltet.")
                        .font(.footnote)
                        .foregroundStyle(Color.red)
                    Button("iOS-Einstellungen öffnen") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
            if settings.notifyNewEpisodes {
                Button {
                    Task { await watcher.checkNow() }
                } label: {
                    HStack {
                        Text("Jetzt prüfen")
                        if watcher.isChecking { Spacer(); ProgressView() }
                    }
                }
                .disabled(watcher.isChecking)
                HStack {
                    Text("Zuletzt geprüft")
                    Spacer()
                    Text(lastCheckText).foregroundStyle(Theme.textSecondary)
                }
            }
        } header: {
            Text("Benachrichtigungen")
        } footer: {
            Text("Die App prüft deine Favoriten selbst, ohne Server: beim Öffnen und, soweit iOS es zulässt, gelegentlich im Hintergrund. Bei per Sideload installierten Apps ist die Hintergrundprüfung unzuverlässig; sicher funktioniert die Prüfung beim Öffnen der App. Beim ersten Mal wird nur der aktuelle Stand gemerkt. Die Streak-Erinnerung kommt zur gewählten Uhrzeit nur an Tagen, an denen du noch keine ganze Folge geschaut hast, und um 22:30 noch einmal, wenn dein Streak sonst endet.")
        }
    }
}

// MARK: Info

private struct InfoSection: View {
    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(version) (\(build))"
    }

    var body: some View {
        Section {
            HStack {
                Text("Version")
                Spacer()
                Text(versionText).foregroundStyle(Theme.textSecondary)
            }
            if let url = URL(string: "https://github.com/Emanschi/aniworld-ios/issues") {
                Link(destination: url) {
                    Label("Fehler melden", systemImage: "ladybug")
                }
            }
            NavigationLink {
                LicensesView()
            } label: {
                Label("Lizenzen & rechtliche Hinweise", systemImage: "doc.text")
            }
            if let url = URL(string: "https://github.com/dxmoc/aniworld-cli") {
                Link(destination: url) {
                    Label("Originalprojekt auf GitHub", systemImage: "link")
                }
            }
        } header: {
            Text("Info")
        } footer: {
            Text("Diese App ist eine iOS-Portierung von aniworld-cli (dxmoc) und steht wie das Original unter der GPL-3.0. Sie hostet keine Inhalte, sondern verlinkt ausschließlich auf Streams von aniworld.to. Für die Inhalte sind allein die jeweiligen Anbieter verantwortlich.")
        }
    }
}

// MARK: Downloads

private struct DownloadsSettingsSection: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(DownloadManager.self) private var downloads
    @State private var confirmDeleteAll = false

    var body: some View {
        @Bindable var settings = settings
        Section {
            Toggle("Downloads komprimieren", isOn: $settings.compressDownloads)
                .tint(Theme.accent)

            if settings.compressDownloads {
                Picker("Komprimierung", selection: $settings.downloadQuality) {
                    ForEach(DownloadQuality.allCases) { quality in
                        Text(quality.title).tag(quality)
                    }
                }
            }

            Toggle("Gesehene Folgen automatisch löschen", isOn: $settings.autoDeleteWatchedDownloads)
                .tint(Theme.accent)

            HStack {
                Text("Belegter Speicher")
                Spacer()
                Text(DownloadFormat.bytes(downloads.totalBytes))
                    .foregroundStyle(Theme.textSecondary)
            }

            if !downloads.records.isEmpty {
                Button("Downloads löschen", role: .destructive) {
                    confirmDeleteAll = true
                }
            }
        } header: {
            Text("Downloads & Speicher")
        } footer: {
            Text("Kodiert heruntergeladene MP4-Dateien nach dem Download auf dem Gerät neu, um Speicher zu sparen. „Hoch“ nutzt HEVC in Originalauflösung, die kleineren Stufen verkleinern auf 720p bzw. 480p. Wie viel das spart, hängt vom Video ab; wird die Datei nicht kleiner, bleibt das Original. HLS-Downloads werden nicht komprimiert.")
        }
        .confirmationDialog("Downloads löschen?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            let watched = downloads.finished(watchedOnly: true).count
            if watched > 0 {
                Button("Nur gesehene löschen (\(watched))", role: .destructive) { downloads.deleteWatched() }
            }
            Button("Alle löschen (\(downloads.records.count))", role: .destructive) {
                downloads.deleteAll()
            }
            Button("Abbrechen", role: .cancel) {}
        }
    }
}

#Preview("Einstellungen") {
    SettingsView().previewEnvironment()
}
