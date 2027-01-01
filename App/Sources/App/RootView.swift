import SwiftUI
import AniworldKit

/// Tab bar shell.
struct RootView: View {
    private enum AppTab { case home, search, history, favorites, settings }

    @State private var selectedTab = AppTab.home
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(LibrarySyncService.self) private var sync
    @Environment(EpisodeWatcher.self) private var watcher
    @Environment(LibraryStore.self) private var library
    @Environment(AniworldAuthStore.self) private var auth
    @Environment(DownloadManager.self) private var downloads
    @Environment(SettingsStore.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("notice.aniworldAccount054.seen") private var accountNoticeSeen = false
    @State private var updates = AppUpdateChecker.shared
    @State private var patchNotes: PatchNotesPayload?
    @State private var announcements = AnnouncementCenter.shared
    @State private var announcement: AnnouncementPayload?
    @State private var pendingPatchNotes: [PatchNoteEntry]?
    @State private var didCheckPatchNotes = false
    @State private var showAccountNotice = false
    @State private var pendingLoginFromNotice = false
    @State private var showAccountLogin = false
    @State private var showStats = false
    @State private var pendingDeepLink: URL?
    /// Exercises on screen, nil = no tutorial.
    @State private var tutorialSteps: [TutorialStep]?
    @State private var tutorialIsFirstTime = true
    @AppStorage(TutorialGate.replayKey) private var replayTutorial = false
    @Environment(\.openURL) private var openURL

    /// Split into steps: as one long chain the type checker of the release build (Xcode 26) gives up.
    var body: some View {
        withDeferredEvents
            // Startet die Wiedergabe, verschwinden Serien-/Statistik-Sheet, sonst liefe der Player dahinter.
            .onChange(of: playback.activeSession?.id) { _, newID in
                if newID != nil {
                    watcher.pendingOpenSeries = nil
                    showStats = false
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    Task { await updates.check() }
                    Task { await announcements.check() }
                }
            }
    }

    private var tabs: some View {
        TabView(selection: $selectedTab) {
            HomeView()
                .tabItem { Label("Start", systemImage: "house.fill") }
                .tag(AppTab.home)
            SearchView()
                .tabItem { Label("Suche", systemImage: "magnifyingglass") }
                .tag(AppTab.search)
            HistoryView()
                .tabItem { Label("Weiterschauen", systemImage: "play.circle.fill") }
                .tag(AppTab.history)
            FavoritesView()
                .tabItem { Label("Favoriten", systemImage: "heart.fill") }
                .tag(AppTab.favorites)
            SettingsView()
                .tabItem { Label("Einstellungen", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        .tint(Theme.accent)
        .onChange(of: selectedTab) { _, tab in
            switch tab {
            case .home: EventLog.shared.add("Start geöffnet")
            case .search: EventLog.shared.add("Suche geöffnet")
            case .history: EventLog.shared.add("Weiterschauen geöffnet")
            case .favorites: EventLog.shared.add("Favoriten geöffnet")
            case .settings: EventLog.shared.add("Einstellungen geöffnet")
            }
        }
        // Not a fullScreenCover: while Picture in Picture plays, the player stays mounted (so the
        // AVPlayer / AVPlayerLayer survive) but is invisible and does not take touches.
        .overlay {
            if let session = playback.activeSession {
                PlayerScreen(session: session)
                    .id(session.id)
                    .opacity(playback.isMinimized ? 0 : 1)
                    .allowsHitTesting(!playback.isMinimized)
                    .accessibilityHidden(playback.isMinimized)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: playback.isMinimized)
    }

    private var withSetupSheets: some View {
        @Bindable var sync = sync
        return tabs
            .fullScreenCover(isPresented: Binding<Bool>(
                get: { tutorialSteps != nil },
                set: { shown in if !shown { tutorialSteps = nil } }
            ), onDismiss: { processDeferred() }) {
                TutorialView(steps: tutorialSteps ?? [], isFirstTime: tutorialIsFirstTime) {
                    TutorialGate.finish()
                    tutorialSteps = nil
                }
            }
            .sheet(isPresented: $sync.showOnboarding, onDismiss: {
                if !sync.isConfigured { sync.skipOnboarding() }
            }) {
                SyncOnboardingView()
            }
            .sheet(isPresented: Binding<Bool>(
                // One-time, skippable prompt; waits until no other sheet, alert or the player is up.
                get: { downloads.showFolderPrompt && didCheckPatchNotes
                    && !isBlockingPresentation && pendingPatchNotes == nil
                    && !updates.shouldShowPopup && !showStats },
                set: { shown in if !shown { downloads.dismissFolderPrompt() } }
            )) {
                DownloadFolderPromptView()
            }
            .sheet(item: conflictBinding) { (info: SyncConflictInfo) in
                SyncConflictSheet(info: info)
            }
    }

    private var withUpdateAlert: some View {
        withSetupSheets
            .alert(
                "Update verfügbar",
                isPresented: Binding<Bool>(
                    // Only when no other sheet (sync setup, patch notes) or the player is on screen.
                    get: { updates.shouldShowPopup && playback.activeSession == nil && tutorialSteps == nil
                        && patchNotes == nil && announcement == nil && !sync.showOnboarding
                        && !showAccountNotice && !showAccountLogin },
                    set: { shown in if !shown { updates.postpone() } }
                ),
                presenting: updates.availableUpdate
            ) { (update: AppUpdate) in
                Button("Zum Release") {
                    updates.postpone()
                    openURL(update.url)
                }
                Button("Später aktualisieren", role: .cancel) {
                    updates.postpone()
                }
            } message: { (update: AppUpdate) in
                Text("AniWorld \(update.version) ist verfügbar (installiert: \(AppVersion.version)). Auf der Release-Seite findest du die IPA und die Anleitung zum Installieren.")
            }
    }

    private var withAlerts: some View {
        withUpdateAlert
            .alert("Hinweis", isPresented: Binding<Bool>(
                get: { downloads.notice != nil || playback.notice != nil || sync.notice != nil },
                set: { shown in if !shown { downloads.notice = nil; playback.notice = nil; sync.notice = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(downloads.notice ?? playback.notice ?? sync.notice ?? "")
            }
            .onChange(of: settings.autoDeleteWatchedDownloads) { _, on in
                if on { downloads.removeWatched() }
            }
            .alert(
                "Bibliothek beschädigt",
                isPresented: Binding<Bool>(
                    get: { library.isDamaged && didCheckPatchNotes && !isBlockingPresentation
                        && pendingPatchNotes == nil && !updates.shouldShowPopup },
                    set: { shown in if !shown { library.acknowledgeDamage() } })
            ) {
                if sync.lastBackupAt != nil {
                    Button("Sicherung wiederherstellen") {
                        sync.recoverFromBackup()
                        library.acknowledgeDamage()
                    }
                }
                Button(sync.lastBackupAt == nil ? "OK" : "Ohne Sicherung weiter", role: .cancel) {
                    library.acknowledgeDamage()
                }
            } message: {
                Text(damageMessage)
            }
    }

    private var withNoticeSheets: some View {
        withAlerts
            .sheet(item: $patchNotes) { (payload: PatchNotesPayload) in
                PatchNotesSheet(entries: payload.entries)
            }
            .sheet(item: $announcement) { (payload: AnnouncementPayload) in
                AnnouncementSheet(items: payload.items)
            }
            .sheet(isPresented: $showAccountNotice, onDismiss: {
                accountNoticeSeen = true
                if pendingLoginFromNotice {
                    pendingLoginFromNotice = false
                    showAccountLogin = true
                } else {
                    processDeferred()
                }
            }) {
                AccountRecommendationSheet(
                    onSignIn: {
                        pendingLoginFromNotice = true
                        accountNoticeSeen = true
                        showAccountNotice = false
                    },
                    onDismiss: {
                        accountNoticeSeen = true
                        showAccountNotice = false
                    }
                )
            }
            .sheet(isPresented: $showAccountLogin, onDismiss: {
                processDeferred()
            }) {
                AniworldLoginSheet()
            }
    }

    private var withContentSheets: some View {
        @Bindable var watcher = watcher
        return withNoticeSheets
            .sheet(item: $watcher.pendingOpenSeries) { (series: SeriesSummary) in
                NavigationStack {
                    SeriesDetailView(series: series)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Schließen") { watcher.pendingOpenSeries = nil }
                            }
                        }
                }
            }
            .sheet(isPresented: $showStats) {
                NavigationStack {
                    StatsView()
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Schließen") { showStats = false }
                            }
                        }
                }
            }
    }

    private var withStartup: some View {
        withContentSheets
            .onOpenURL { handleWidgetURL($0) }
            .onChange(of: watcher.tappedSeries, initial: true) { _, _ in openTappedSeries() }
            .task {
                sync.start()
                if !didCheckPatchNotes {
                    didCheckPatchNotes = true
                    pendingPatchNotes = PatchNotesStore.consumePendingNotes()
                    presentPatchNotesIfPossible()
                    // Already loaded by the background refresh, so nothing changes that would trigger it.
                    presentAnnouncementIfPossible()
                    presentAccountNoticeIfPossible()
                    presentTutorialIfPossible()
                }
                async let announced: Void = announcements.check()
                await updates.check()
                await announced
            }
    }

    private var withDeferredEvents: some View {
        withStartup
            .onChange(of: sync.showOnboarding) { _, _ in processDeferred() }
            .onChange(of: sync.conflict == nil) { _, _ in processDeferred() }
            .onChange(of: playback.activeSession == nil) { _, _ in processDeferred() }
            .onChange(of: playback.isMinimized) { _, _ in processDeferred() }
            .onChange(of: patchNotes == nil) { _, _ in processDeferred() }
            .onChange(of: announcement == nil) { _, _ in processDeferred() }
            .onChange(of: announcements.unread.isEmpty) { _, _ in processDeferred() }
            .onChange(of: watcher.pendingOpenSeries == nil) { _, _ in processDeferred() }
            .onChange(of: showStats) { _, _ in processDeferred() }
            .onChange(of: downloads.showFolderPrompt) { _, _ in processDeferred() }
            .onChange(of: updates.shouldShowPopup) { _, _ in processDeferred() }
            .onChange(of: library.isDamaged) { _, _ in processDeferred() }
            .onChange(of: replayTutorial) { _, _ in processDeferred() }
    }

    private var damageMessage: String {
        let intro = "Favoriten, Verlauf und Fortschritt konnten nicht gelesen werden. Die beschädigte Datei wurde aufgehoben und nicht überschrieben."
        guard let date = sync.lastBackupAt else {
            return intro + " Eine Sicherung gibt es auf diesem Gerät noch nicht. Ist die Synchronisierung eingerichtet, kommen die Daten von dort zurück."
        }
        let when = date.formatted(date: .abbreviated, time: .shortened)
        return intro + " Du kannst die letzte Sicherung vom \(when) wiederherstellen."
    }

    /// Der Abgleich-Dialog wartet, solange Serien-/Statistik-Sheet oben liegen (zwei Sheets gleichzeitig
    /// gehen nicht). Er lässt sich nur über seine Buttons schließen, deshalb ignoriert `set` alles.
    private var conflictBinding: Binding<SyncConflictInfo?> {
        Binding(
            get: { (showStats || watcher.pendingOpenSeries != nil) ? nil : sync.conflict },
            set: { _ in }
        )
    }

    /// True, solange ein Sheet von RootView oder der Player (nicht minimiert) im Vordergrund ist.
    private var isBlockingPresentation: Bool {
        sync.showOnboarding || sync.conflict != nil || patchNotes != nil || announcement != nil
            || showAccountNotice || showAccountLogin || tutorialSteps != nil
            || watcher.pendingOpenSeries != nil || showStats
            || (playback.activeSession != nil && !playback.isMinimized)
    }

    /// Deep Links der Widgets: aniworld://series/<slug>, aniworld://stats, aniworld://home.
    /// Liegt gerade ein anderes Sheet oben, wird der Link gemerkt und nach dem Schließen geöffnet.
    private func handleWidgetURL(_ url: URL) {
        guard url.scheme == WidgetShared.urlScheme else { return }
        if isBlockingPresentation {
            pendingDeepLink = url
        } else {
            applyDeepLink(url)
        }
    }

    private func applyDeepLink(_ url: URL) {
        switch url.host {
        case "series":
            let slug = url.lastPathComponent
            guard slug.range(of: "^[a-z0-9][a-z0-9-]*$", options: .regularExpression) != nil else { return }
            if let series = library.history.first(where: { $0.series.slug == slug })?.series
                ?? library.favorites.first(where: { $0.series.slug == slug })?.series {
                watcher.pendingOpenSeries = series
            } else if let pageURL = URL(string: "https://aniworld.to/anime/\(slug)") {
                watcher.pendingOpenSeries = SeriesSummary(slug: slug, title: slug, url: pageURL)
            }
        case "stats":
            showStats = true
        default:
            break // home: die App ist damit schon offen
        }
    }

    /// Eine angetippte Mitteilung wartet, bis Player oder Sheet geschlossen sind.
    private func openTappedSeries() {
        guard let series = watcher.tappedSeries, !isBlockingPresentation else { return }
        watcher.tappedSeries = nil
        watcher.pendingOpenSeries = series
    }

    /// Wer zuerst da war, bleibt oben; der andere (Deep Link / Patchnotes / Hinweis) folgt nach dem Schließen.
    private func processDeferred() {
        if let url = pendingDeepLink, !isBlockingPresentation {
            pendingDeepLink = nil
            applyDeepLink(url)
        }
        openTappedSeries()
        presentPatchNotesIfPossible()
        presentAnnouncementIfPossible()
        presentAccountNoticeIfPossible()
        presentTutorialIfPossible()
    }

    /// The tutorial comes last, when the start page would be free: after sync setup, patch notes, account and
    /// folder hint.
    private func presentTutorialIfPossible() {
        guard canPresentTutorial else { return }
        Task {
            // A sheet that is just closing has to be gone first, otherwise iOS drops the new one.
            try? await Task.sleep(for: .milliseconds(600))
            guard canPresentTutorial else { return }
            tutorialIsFirstTime = TutorialGate.isFirstTime()
            let steps = TutorialGate.pendingSteps()
            // A replay is asked for once; closing the app during it must not bring it back at the next start.
            replayTutorial = false
            tutorialSteps = steps
        }
    }

    private var canPresentTutorial: Bool {
        didCheckPatchNotes && !isBlockingPresentation && playback.activeSession == nil
            && pendingPatchNotes == nil && !downloads.showFolderPrompt && !library.isDamaged
            && !updates.shouldShowPopup && pendingDeepLink == nil && watcher.tappedSeries == nil
            && !TutorialGate.pendingSteps().isEmpty
    }

    /// Shows pending patch notes only while no other sheet / cover is up.
    private func presentPatchNotesIfPossible() {
        guard let entries = pendingPatchNotes, patchNotes == nil else { return }
        guard !sync.showOnboarding, sync.conflict == nil, playback.activeSession == nil, announcement == nil,
              !showAccountNotice, !showAccountLogin, tutorialSteps == nil,
              watcher.pendingOpenSeries == nil, !showStats else { return }
        pendingPatchNotes = nil
        patchNotes = PatchNotesPayload(entries: entries)
    }

    /// Messages from the developer, after everything that was there first (also the update popup).
    private func presentAnnouncementIfPossible() {
        guard canPresentAnnouncement else { return }
        Task {
            // A sheet that is just closing has to be gone first, otherwise iOS drops the new one.
            try? await Task.sleep(for: .milliseconds(600))
            guard canPresentAnnouncement else { return }
            let items = announcements.unread
            announcements.markSeen(items)
            announcement = AnnouncementPayload(items: items)
        }
    }

    private var canPresentAnnouncement: Bool {
        didCheckPatchNotes && !announcements.unread.isEmpty && !isBlockingPresentation && playback.activeSession == nil
            && pendingPatchNotes == nil && !downloads.showFolderPrompt && !library.isDamaged && !updates.shouldShowPopup
    }

    /// Shows the one-time red account recommendation popup after update / patch notes.
    private func presentAccountNoticeIfPossible() {
        guard !accountNoticeSeen, !auth.isSignedIn, !showAccountNotice, !showAccountLogin,
              tutorialSteps == nil else { return }
        guard !sync.showOnboarding, sync.conflict == nil, patchNotes == nil, pendingPatchNotes == nil, announcement == nil,
              playback.activeSession == nil, watcher.pendingOpenSeries == nil, !showStats else { return }
        showAccountNotice = true
    }
}

#Preview("App") {
    RootView().previewEnvironment()
}
