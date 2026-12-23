import SwiftUI
import AniworldKit

@main
struct AniworldApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var env: AppEnvironment
    @Environment(\.scenePhase) private var scenePhase

    @MainActor
    init() {
        let env = AppEnvironment.live()
        _env = State(initialValue: env)
        // Muss vor dem Ende des App-Starts passieren (BGTaskScheduler.register).
        env.watcher.configure()
        env.widgets.start()
        env.settingsSync.start()
        // Nach einem neuen Sideload gilt sofort das neue Ablaufdatum, auch bei einem Start im Hintergrund.
        Task { await env.sideloadReminder.reschedule() }
    }

    /// Still set at the next start if the app never got to the background, so it probably crashed.
    private static let runningKey = "eventLog.isRunning"
    @MainActor private static var wasActive = false

    @MainActor
    private func noteActive() {
        if !Self.wasActive, UserDefaults.standard.bool(forKey: Self.runningKey) {
            EventLog.shared.add("App wurde beim letzten Mal unerwartet beendet", error: nil)
        }
        Self.wasActive = true
        UserDefaults.standard.set(true, forKey: Self.runningKey)
        EventLog.shared.add("App geöffnet")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(env.library)
                .environment(env.settings)
                .environment(env.playback)
                .environment(env.sync)
                .environment(env.downloads)
                .environment(env.watcher)
                .environment(env.stats)
                .environment(env.streakReminders)
                .environment(env.sideloadReminder)
                .environment(env.network)
                .environment(env.auth)
                .environment(\.aniworld, env.service)
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase) { _, newPhase in
                    switch newPhase {
                    case .active:
                        noteActive()
                        Task { await env.watcher.runIfDue() }
                        env.widgets.appBecameActive()
                        env.streakReminders.scheduleSoon()
                        env.auth.checkExpiry()
                        env.downloads.refill.refillAllIfDue()
                        Task { await env.sideloadReminder.reschedule() }
                    case .background:
                        UserDefaults.standard.set(false, forKey: Self.runningKey)
                        env.watcher.scheduleBackgroundRefresh()
                        env.widgets.flush()
                        Task { await env.streakReminders.reschedule() }
                    default:
                        break
                    }
                }
        }
    }
}

/// Wires up the shared objects. Views read them via `@Environment`.
@MainActor
struct AppEnvironment {
    let service: AniworldService
    let library: LibraryStore
    let settings: SettingsStore
    let playback: PlaybackCoordinator
    let sync: LibrarySyncService
    let downloads: DownloadManager
    let watcher: EpisodeWatcher
    let stats: WatchStatsStore
    let widgets: WidgetSnapshotWriter
    let streakReminders: StreakReminderScheduler
    let sideloadReminder: SideloadReminderScheduler
    let settingsSync: SettingsSync
    let network: NetworkStatus
    let auth: AniworldAuthStore

    static func live() -> AppEnvironment {
        make(service: AniworldClient())
    }

    static func make(service: AniworldService, stats: WatchStatsStore? = nil) -> AppEnvironment {
        let stats: WatchStatsStore = stats ?? WatchStatsStore()
        let library = LibraryStore()
        let settings = SettingsStore()
        let network = NetworkStatus()
        let auth = AniworldAuthStore()
        let downloads = DownloadManager(service: service, settings: settings, library: library,
                                        stats: stats, network: network)
        let playback = PlaybackCoordinator(service: service, library: library, settings: settings)
        playback.downloadedEpisodes = { [weak downloads] slug in
            downloads?.records.filter { $0.series.slug == slug }.map(\.episode) ?? []
        }
        let watcher = EpisodeWatcher(service: service, library: library, settings: settings)
        let streakReminders = StreakReminderScheduler(stats: stats, settings: settings)
        let sideloadReminder = SideloadReminderScheduler(settings: settings)
        let settingsSync = SettingsSync(settings: settings)
        settingsSync.onApplied = { [weak watcher] in
            Task {
                // Eine Mitteilung wurde auf einem anderen Gerät eingeschaltet: Hier braucht sie auch die Erlaubnis.
                if settings.notifyNewEpisodes || settings.streakReminders || settings.sideloadReminder {
                    await watcher?.requestAuthorizationIfUndecided()
                }
                streakReminders.scheduleSoon()
                await sideloadReminder.reschedule()
            }
        }
        return AppEnvironment(
            service: service, library: library, settings: settings,
            playback: playback,
            sync: LibrarySyncService(library: library, stats: stats, settings: settingsSync),
            downloads: downloads,
            watcher: watcher,
            stats: stats,
            widgets: WidgetSnapshotWriter(stats: stats, library: library),
            streakReminders: streakReminders,
            sideloadReminder: sideloadReminder,
            settingsSync: settingsSync,
            network: network,
            auth: auth
        )
    }
}

private struct AniworldServiceKey: EnvironmentKey {
    static let defaultValue: AniworldService = AniworldClient()
}

extension EnvironmentValues {
    var aniworld: AniworldService {
        get { self[AniworldServiceKey.self] }
        set { self[AniworldServiceKey.self] = newValue }
    }
}
