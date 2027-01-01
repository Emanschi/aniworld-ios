import Foundation
import AniworldKit
import Observation
import UIKit

/// Keeps the local library in sync with other devices (also Android) through a user-picked folder, usually in
/// iCloud Drive, or the user's own WebDAV storage (`.aniworld-sync/devices/<deviceID>.json`, one file per device).
/// Reading and writing runs off the main actor; merging and applying happens on the main actor.
@MainActor
@Observable
final class LibrarySyncService {
    // MARK: Observable state (for Settings / onboarding)

    private(set) var target: SyncTarget?
    var isConfigured: Bool { target != nil }
    private(set) var isSyncing = false
    private(set) var lastSyncAt: Date?
    private(set) var lastError: String?
    private(set) var devices: [SyncDevice] = []
    /// Files of other devices that could not be read in the last sync.
    private(set) var unreadableFiles = 0
    /// Short feedback after an export or import.
    var notice: String?
    /// Drives the first-launch onboarding sheet.
    var showOnboarding = false
    /// Set when merging would remove or replace local data; the app asks the user (nothing is applied
    /// and nothing is written until `resolveConflict` is called).
    var conflict: SyncConflictInfo?
    /// Date of the newest local backup (nil = none), for the settings section.
    private(set) var lastBackupAt: Date?

    // MARK: Internals

    private enum Mode { case full, writeOnly }

    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let stats: WatchStatsStore
    @ObservationIgnored private let settings: SettingsSync
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var started = false
    @ObservationIgnored private var tokens: [NSObjectProtocol] = []
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSince: Date?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var retryCount = 0
    @ObservationIgnored private var queuedMode: Mode?
    @ObservationIgnored private var lastWrittenState: LibraryState?
    @ObservationIgnored private var lastWrittenSettings: [String: SettingEntry]?
    @ObservationIgnored private var lastWriteAt: Date?
    @ObservationIgnored private var lastWrittenStatsRevision: Int?
    @ObservationIgnored private var lastRemoteSnapshots: [SyncSnapshot] = []
    /// Counts up when the target changes, so a sync still running for the old one doesn't touch anything.
    @ObservationIgnored private var targetGeneration = 0
    @ObservationIgnored private let backups = LibraryBackupStore.standard()

    private static let deviceIDKey = "sync.deviceID"
    private static let dismissedKey = "sync.onboardingDismissed"
    private static let lastSyncKey = "sync.lastSyncAt"
    private static let debounceSeconds: TimeInterval = 5
    private static let maxDebounceSeconds: TimeInterval = 60
    private static let heartbeatSeconds: TimeInterval = 3600

    let deviceID: String

    init(library: LibraryStore, stats: WatchStatsStore, settings: SettingsSync) {
        self.library = library
        self.stats = stats
        self.settings = settings
        let defaults = UserDefaults.standard
        if let id = defaults.string(forKey: Self.deviceIDKey) {
            deviceID = id
        } else {
            let id = UUID().uuidString
            defaults.set(id, forKey: Self.deviceIDKey)
            deviceID = id
        }
        target = Self.storedTarget()
        if let t = defaults.object(forKey: Self.lastSyncKey) as? Date { lastSyncAt = t }
        lastBackupAt = backups?.latest()?.createdAt
    }

    var deviceName: String { UIDevice.current.name }

    private static func storedTarget() -> SyncTarget? {
        if let account = WebDavCredentials.summary { return .webDav(host: account.host, folder: account.folder) }
        return FolderBookmark.isStored ? .folder : nil
    }

    private func store() throws -> any SyncStore {
        if WebDavCredentials.isStored {
            guard let account = WebDavCredentials.load() else { throw SyncError.passwordMissing }
            return try WebDavStore(account: account)
        }
        guard let picked = FolderBookmark.resolve() else { throw SyncError.folderUnavailable }
        return FolderSyncStore(picked: picked)
    }

    // MARK: Lifecycle

    /// Idempotent. Call once the UI is up.
    func start() {
        guard !started else { return }
        started = true

        library.onChange = { [weak self] in self?.libraryDidChange() }
        stats.onChange = { [weak self] in self?.libraryDidChange() }
        settings.onChange = { [weak self] in self?.libraryDidChange() }

        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                         object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.requestSync(.full, background: false) }
        })
        let resign: [Notification.Name] = [
            UIApplication.willResignActiveNotification,
            UIApplication.didEnterBackgroundNotification,
        ]
        for name in resign {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.requestSync(.writeOnly, background: true) }
            })
        }

        showOnboarding = !isConfigured && !defaults.bool(forKey: Self.dismissedKey)
        requestSync(.full, background: false)
    }

    // MARK: Setup

    /// Called with the folder the user picked.
    func configure(pickedFolder url: URL) {
        do {
            try FolderBookmark.save(url)
        } catch {
            lastError = "Ordner konnte nicht gespeichert werden: \(error.localizedDescription)"
            return
        }
        WebDavCredentials.clear()
        targetChanged()
    }

    /// Checks the login of a WebDAV storage and switches the sync to it. Returns an error text, nil on success.
    func connect(webDav account: WebDavAccount) async -> String? {
        do {
            let found = try await WebDavStore(account: account).connect()
            guard WebDavCredentials.save(found) else {
                target = Self.storedTarget()
                return "Das Passwort konnte nicht im Schlüsselbund gespeichert werden."
            }
        } catch {
            return error.localizedDescription
        }
        FolderBookmark.clear()
        targetChanged()
        return nil
    }

    private func targetChanged() {
        target = Self.storedTarget()
        defaults.set(true, forKey: Self.dismissedKey)
        showOnboarding = false
        resetRunState()
        requestSync(.full, background: false, force: true)
    }

    private func resetRunState() {
        targetGeneration += 1
        conflict = nil
        lastRemoteSnapshots = []
        lastError = nil
        lastWrittenState = nil
        lastWrittenStatsRevision = nil
        lastWrittenSettings = nil
        devices = []
        unreadableFiles = 0
        retryTask?.cancel()
        retryCount = 0
    }

    func skipOnboarding() {
        defaults.set(true, forKey: Self.dismissedKey)
        showOnboarding = false
    }

    /// Forgets the folder or login; local data is kept.
    func disable() {
        FolderBookmark.clear()
        WebDavCredentials.clear()
        target = nil
        resetRunState()
        lastSyncAt = nil
        defaults.removeObject(forKey: Self.lastSyncKey)
        debounceTask?.cancel()
        // Don't show the onboarding again right after switching sync off.
        defaults.set(true, forKey: Self.dismissedKey)
    }

    func syncNow() {
        requestSync(.full, background: false, force: true)
    }

    // MARK: Export & import

    /// Everything in one file, readable by the Android app too.
    func exportData() throws -> Data {
        try JSONEncoder().encode(SyncSnapshot(deviceID: deviceID, deviceName: deviceName, state: library.exportState(),
                                              stats: stats.exportState(), settings: settings.exportAll()))
    }

    /// Merges an exported file (or the sync file of a device) into this device.
    func importFile(_ url: URL) async {
        let data = await Task.detached(priority: .userInitiated) { () -> Data? in
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            return try? Data(contentsOf: url)
        }.value
        guard let data, let snapshot = try? JSONDecoder().decode(SyncSnapshot.self, from: data) else {
            notice = "Das ist keine Sicherung von AniWorld."
            return
        }
        guard snapshot.schemaVersion <= SyncSnapshot.currentSchemaVersion else {
            notice = "Diese Datei stammt aus einer neueren App-Version."
            return
        }
        let plan = SyncPlanner.plan(local: library.exportState(), localStats: stats.exportState(),
                                    localDeviceName: deviceName, remote: [snapshot])
        if plan.needsDecision {
            conflict = SyncConflictInfo(local: plan.local, remote: plan.remote, losses: plan.losses, reasons: plan.reasons,
                                        remoteSnapshots: [snapshot], isFromFile: true)
            return
        }
        library.apply(merged: plan.merged)
        stats.apply(merged: plan.mergedStats)
        settings.merge([snapshot.settings], complete: false)
        library.flush()
        notice = "Die Daten wurden übernommen."
        requestSync(.full, background: false, force: true)
    }

    // MARK: Conflict decision & backups

    /// The user's answer from the "Gespeicherte Stände unterscheiden sich" sheet.
    func resolveConflict(_ choice: SyncConflictChoice) {
        guard let info = conflict else { return }
        conflict = nil
        if info.isFromFile, choice == .keepLocal {
            requestSync(.full, background: false)
            return
        }
        let now = Date()
        let local = library.exportState()
        let localStats = stats.exportState()
        let remoteStates: [LibraryState] = info.remoteSnapshots.map { $0.state }
        let remoteStats: [StatsState] = info.remoteSnapshots.map { $0.statsState }
        let remoteSettings = info.remoteSnapshots.map { $0.settings }
        // Whatever happens next may remove local data: keep a copy first.
        let reason: String
        switch choice {
        case .merge: reason = "Vor dem Zusammenführen"
        case .adoptRemote: reason = "Vor dem Übernehmen der anderen Daten"
        case .keepLocal: reason = "Vor dem Behalten dieses Geräts"
        }
        writeBackup(reason: reason, library: local, stats: localStats)

        switch choice {
        case .merge:
            library.apply(merged: LibraryMerge.merge([local] + remoteStates, now: now))
            stats.apply(merged: StatsMerge.merge([localStats] + remoteStats, now: now))
            settings.merge(remoteSettings, complete: false, now: now)
        case .adoptRemote:
            let adopted = SyncPlanner.adoptRemote(remote: info.remoteSnapshots, localStats: localStats, now: now)
            library.apply(merged: adopted.library)
            stats.apply(merged: adopted.stats)
            settings.adopt(remoteSettings)
        case .keepLocal:
            library.apply(merged: SyncPlanner.assertLocal(local, over: remoteStates, now: now))
            stats.assertLocal(floor: remoteStats.compactMap { $0.resetAt }.max())
            settings.assertLocal(over: remoteSettings, now: now)
        }
        library.flush()
        requestSync(.full, background: false, force: true)
    }

    /// Puts the newest backup back and makes this device authoritative again (so the next sync
    /// doesn't undo it). Returns false if there is no readable backup.
    @discardableResult
    func restoreLastBackup() -> Bool {
        guard let backup = backups?.latest() else { return false }
        conflict = nil
        // The current state is saved first, so the restore itself can be undone.
        writeBackup(reason: "Vor dem Wiederherstellen", library: library.exportState(), stats: stats.exportState())
        let remoteStates: [LibraryState] = lastRemoteSnapshots.map { $0.state }
        library.apply(merged: SyncPlanner.assertLocal(backup.library, over: remoteStates))
        stats.assertLocal(restoring: backup.stats,
                          floor: lastRemoteSnapshots.compactMap { $0.statsResetAt }.max())
        library.flush()
        requestSync(.full, background: false, force: true)
        return true
    }

    /// After a damaged library file: adds the newest backup to what is there now. Unlike
    /// `restoreLastBackup` it never overrides newer data of other devices.
    func recoverFromBackup() {
        guard let backup = backups?.latest() else { return }
        library.apply(merged: LibraryMerge.merge([library.exportState(), backup.library]))
        stats.apply(merged: StatsMerge.merge([stats.exportState(), backup.stats]))
        library.flush()
        requestSync(.full, background: false, force: true)
    }

    private func writeBackup(reason: String, library: LibraryState, stats: StatsState) {
        guard let backups else { return }
        let backup = LibraryBackup(createdAt: Date(), reason: reason, library: library, stats: stats)
        if (try? backups.write(backup)) != nil { lastBackupAt = backup.createdAt }
    }

    // MARK: Triggers

    private func libraryDidChange() {
        guard isConfigured else { return }
        let now = Date()
        if pendingSince == nil { pendingSince = now }
        let waited = now.timeIntervalSince(pendingSince ?? now)
        let delay = max(0, min(Self.debounceSeconds, Self.maxDebounceSeconds - waited))
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.pendingSince = nil
            self?.requestSync(.writeOnly, background: false)
        }
    }

    private func requestSync(_ mode: Mode, background: Bool, force: Bool = false) {
        guard isConfigured else { return }
        if isSyncing {
            // Run again afterwards; a full sync supersedes a write-only one.
            if queuedMode != .full { queuedMode = mode }
            return
        }
        Task { [weak self] in
            await self?.run(mode, background: background, force: force)
        }
    }

    // MARK: Sync run

    private final class BackgroundTaskBox: @unchecked Sendable {
        var id = UIBackgroundTaskIdentifier.invalid
    }

    private func run(_ mode: Mode, background: Bool, force: Bool) async {
        // First the question about an imported file, otherwise it would be lost.
        guard isConfigured, !isSyncing, conflict?.isFromFile != true else { return }
        let generation = targetGeneration
        isSyncing = true

        let box = BackgroundTaskBox()
        if background {
            box.id = UIApplication.shared.beginBackgroundTask(withName: "LibrarySync") {
                MainActor.assumeIsolated {
                    if box.id != .invalid {
                        UIApplication.shared.endBackgroundTask(box.id)
                        box.id = .invalid
                    }
                }
            }
        }
        defer {
            if box.id != .invalid {
                UIApplication.shared.endBackgroundTask(box.id)
                box.id = .invalid
            }
        }

        let ownID = deviceID
        var pending = 0
        do {
            let store = try store()
            if mode == .full {
                let read = try await Task.detached(priority: .utility) {
                    try await store.readRemote(ownDeviceID: ownID)
                }.value
                // Meanwhile another target was chosen, or a file was imported that needs a decision.
                guard generation == targetGeneration, conflict?.isFromFile != true else { throw CancellationError() }
                unreadableFiles = read.unreadable
                lastRemoteSnapshots = read.snapshots
                // Compare against the *current* local state (it may have changed during the read).
                // Nothing is applied if the merge would remove or replace local data: the user decides.
                let plan = SyncPlanner.plan(local: library.exportState(), localStats: stats.exportState(),
                                            localDeviceName: deviceName, remote: read.snapshots)
                if plan.needsDecision {
                    var info = SyncConflictInfo(local: plan.local, remote: plan.remote, losses: plan.losses, reasons: plan.reasons,
                                                remoteSnapshots: read.snapshots)
                    if let existing = conflict { info.id = existing.id }
                    conflict = info
                } else {
                    conflict = nil
                    library.apply(merged: plan.merged)
                    stats.apply(merged: plan.mergedStats)
                    settings.merge(read.snapshots.map { $0.settings }, complete: read.isComplete)
                }
                devices = read.snapshots
                    .map { SyncDevice(id: $0.deviceID, name: $0.deviceName, writtenAt: $0.writtenAt) }
                    .sorted { $0.writtenAt > $1.writtenAt }
                pending = read.pendingDownloads
            }

            // While the user has not decided, this device's file stays as it is.
            let state = library.exportState()
            let stale = lastWriteAt.map { Date().timeIntervalSince($0) > Self.heartbeatSeconds } ?? true
            let statsRevision = stats.localRevision
            let ownSettings = settings.export()
            if conflict == nil,
               force || stale || state != lastWrittenState || statsRevision != lastWrittenStatsRevision
                || ownSettings != lastWrittenSettings {
                let snapshot = SyncSnapshot(deviceID: ownID, deviceName: deviceName, state: state,
                                            stats: stats.exportOwnState(), settings: ownSettings)
                try await Task.detached(priority: .utility) {
                    try await store.write(snapshot)
                }.value
                guard generation == targetGeneration else { throw CancellationError() }
                lastWrittenState = state
                lastWrittenStatsRevision = statsRevision
                lastWrittenSettings = ownSettings
                lastWriteAt = Date()
            }
            lastError = nil
            if mode == .full, conflict == nil {
                let now = Date()
                lastSyncAt = now
                defaults.set(now, forKey: Self.lastSyncKey)
            }
        } catch is CancellationError {
            // The sync for the new target follows below.
        } catch where generation != targetGeneration {
            // An error of the old target says nothing about the new one.
        } catch {
            EventLog.shared.add("Synchronisierung fehlgeschlagen", error: error)
            lastError = error.localizedDescription
            if let syncError = error as? SyncError, case .folderDownloading = syncError { pending += 1 }
        }
        isSyncing = false

        if pending > 0, retryCount < 4 {
            retryCount += 1
            retryTask?.cancel()
            retryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard !Task.isCancelled else { return }
                self?.requestSync(.full, background: false)
            }
        } else if pending == 0 {
            retryCount = 0
        }

        if let next = queuedMode {
            queuedMode = nil
            await run(next, background: background, force: false)
        }
    }
}
