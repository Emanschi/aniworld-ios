import AVFoundation
import Foundation
import Network
import Observation
import UIKit
import AniworldKit

// MARK: - Paths

/// File locations. Everything lives under Application Support and is excluded from backups / iCloud.
/// Paths are stored relative to the home directory because the container path changes between installs.
enum DownloadPaths {
    /// `Application Support/Downloads` (created on demand, excluded from backup).
    static var directory: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        var dir = base.appendingPathComponent("Downloads", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }

    static var indexURL: URL { directory.appendingPathComponent("index.json") }

    static func excludeFromBackup(_ url: URL) {
        var copy = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? copy.setResourceValues(values)
    }

    static func relativePath(for url: URL) -> String {
        let home = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().path
        let path = url.resolvingSymlinksInPath().path
        if path.hasPrefix(home + "/") {
            return String(path.dropFirst(home.count + 1))
        }
        return path
    }

    static func absoluteURL(_ relative: String) -> URL {
        if relative.hasPrefix("/") { return URL(fileURLWithPath: relative) }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(relative)
    }

    static func safeName(_ id: String) -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        return String(id.map { allowed.contains($0) ? $0 : "_" })
    }

    /// Size of a file or directory tree in bytes.
    static func diskSize(of url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileSizeKey, .isRegularFileKey]
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        while let next = enumerator.nextObject() {
            guard let fileURL = next as? URL else { continue }
            let values = try? fileURL.resourceValues(forKeys: Set(keys))
            if values?.isRegularFile == true {
                total += Int64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0)
            }
        }
        return total
    }
}

// MARK: - Network Watcher

final class DownloadNetworkWatcher: @unchecked Sendable {
    static let shared = DownloadNetworkWatcher()
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "DownloadNetworkWatcher")
    private let lock = NSLock()
    /// nil until the first path update arrived (we must not claim Wi-Fi before we know).
    private var _wifi: Bool?
    private var _onPathChange: (@Sendable () -> Void)?

    /// Called on the monitor queue whenever the Wi-Fi state changes. Access is synchronized.
    var onPathChange: (@Sendable () -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onPathChange }
        set { lock.lock(); _onPathChange = newValue; lock.unlock() }
    }

    /// True only when a first path update was received and it is a usable Wi-Fi / Ethernet connection.
    var isConnectedToWiFi: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _wifi == true
    }

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            // A personal hotspot is Wi-Fi marked as expensive: it does not count as "WLAN" here.
            let onWiFi = path.status == .satisfied && !path.isExpensive
                && (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
            self.lock.lock()
            let changed = self._wifi != onWiFi
            self._wifi = onWiFi
            let callback = self._onPathChange
            self.lock.unlock()
            if changed { callback?() }
        }
        monitor.start(queue: queue)
    }
}

// MARK: - Background session plumbing

/// Completion handlers handed over by `application(_:handleEventsForBackgroundURLSession:)`.
enum DownloadBackgroundEvents {
    @MainActor static var handlers: [String: () -> Void] = [:]
}

/// Receives all session callbacks (on the main queue) and forwards them to the manager.
final class DownloadSessionDelegate: NSObject, AVAssetDownloadDelegate, URLSessionDownloadDelegate {
    weak var manager: DownloadManager?

    // HLS progress
    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didLoad timeRange: CMTimeRange,
                    totalTimeRangesLoaded loadedTimeRanges: [NSValue], timeRangeExpectedToLoad: CMTimeRange) {
        guard let id = assetDownloadTask.taskDescription else { return }
        var loaded: Double = 0
        for value in loadedTimeRanges {
            loaded += value.timeRangeValue.duration.seconds
        }
        let expected = timeRangeExpectedToLoad.duration.seconds
        let fraction: Double = expected > 0 ? min(1, loaded / expected) : 0
        let m = manager
        Task { @MainActor in m?.updateProgress(id: id, fraction: fraction) }
    }

    // HLS finished
    func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = assetDownloadTask.taskDescription else { return }
        DownloadPaths.excludeFromBackup(location)
        let m = manager
        Task { @MainActor in m?.finished(id: id, location: location, kind: .hls) }
    }

    // File progress
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let m = manager
        if bytesWritten > 0 { Task { @MainActor in m?.noteDownloadBytes(bytesWritten) } }
        guard let id = downloadTask.taskDescription, totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in m?.updateProgress(id: id, fraction: fraction) }
    }

    // File finished: the temporary file is deleted when this returns, so move it synchronously.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription else { return }
        let fm = FileManager.default
        let destination = DownloadPaths.directory.appendingPathComponent(DownloadPaths.safeName(id) + ".mp4")
        let m = manager
        // An error page (404, 403 ...) is also "downloaded" successfully by URLSession; reject it.
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let message = "Serverfehler (\(http.statusCode))"
            EventLog.shared.add("Download-Übertragung fehlgeschlagen", error: http.url.map { AniworldError.http(status: http.statusCode, url: $0) })
            Task { @MainActor in m?.failed(id: id, message: message) }
            return
        }
        do {
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.moveItem(at: location, to: destination)
            DownloadPaths.excludeFromBackup(destination)
            Task { @MainActor in m?.finished(id: id, location: destination, kind: .file) }
        } catch {
            let message = error.localizedDescription
            EventLog.shared.add("Download konnte nicht abgelegt werden", error: error)
            Task { @MainActor in m?.failed(id: id, message: message) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let id = task.taskDescription else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        let message = Self.describe(error)
        EventLog.shared.add("Download-Übertragung fehlgeschlagen", error: error)
        let m = manager
        Task { @MainActor in m?.failed(id: id, message: message) }
    }

    /// Error text plus domain/code (and the underlying error), so a failure on the device can be diagnosed
    /// from the message shown in the download list.
    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        var text = "\(ns.localizedDescription) (\(ns.domain) \(ns.code)"
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
            text += ", \(underlying.domain) \(underlying.code)"
        }
        return text + ")"
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let identifier = session.configuration.identifier ?? ""
        // Delegate queue is `.main`.
        MainActor.assumeIsolated {
            let handler = DownloadBackgroundEvents.handlers.removeValue(forKey: identifier)
            handler?()
        }
    }
}

/// Holds a `UIBackgroundTaskIdentifier` so expiration handlers and tasks can share it.
final class BackgroundTaskBox: @unchecked Sendable {
    var id: UIBackgroundTaskIdentifier = .invalid
}

/// Needed so iOS can hand over background-session events after the app was relaunched.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        // Called on the main thread; store synchronously so `urlSessionDidFinishEvents` can't run first.
        MainActor.assumeIsolated {
            DownloadBackgroundEvents.handlers[identifier] = completionHandler
        }
    }
}

// MARK: - Manager

/// Offline downloads: queue (max. 2 parallel), HLS via `AVAssetDownloadURLSession`, mp4 via a
/// background `URLSession`. State is kept in a local JSON index (never synced).
@MainActor
@Observable
final class DownloadManager {
    static let maxConcurrent = 2
    /// Failed transfers in total before a job gives up.
    static let maxTransferAttempts = 4
    /// Failed transfers of one hoster before it is skipped for this job.
    static let maxFailuresPerHoster = 2
    private static let hlsSessionID = "com.aniworldios.app.downloads.hls"
    private static let fileSessionID = "com.aniworldios.app.downloads.file"

    private(set) var records: [DownloadRecord] = []
    private(set) var jobs: [String: DownloadJob] = [:]

    @ObservationIgnored private let service: AniworldService
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let library: LibraryStore?
    @ObservationIgnored private let stats: WatchStatsStore?
    @ObservationIgnored private let network: NetworkStatus?
    /// "Automatisch nachladen".
    @ObservationIgnored let refill: DownloadRefill
    @ObservationIgnored private let sessionDelegate = DownloadSessionDelegate()
    @ObservationIgnored private var hlsSession: AVAssetDownloadURLSession?
    @ObservationIgnored private var fileSession: URLSession?
    @ObservationIgnored private var resolveTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var compressTasks: [String: Task<Void, Never>] = [:]
    /// Jobs whose transfer was started with `allowsCellularAccess = false` (safe when Wi-Fi drops).
    @ObservationIgnored private var wifiOnlyTasks: Set<String> = []
    /// Jobs whose old session tasks are still being cancelled; they must not be restarted yet.
    @ObservationIgnored private var cancelling: Set<String> = []
    @ObservationIgnored private var restored = false
    @ObservationIgnored private var indexUnavailable = false
    @ObservationIgnored private var policyObserver: NSObjectProtocol?

    /// Observable copy of the Wi-Fi state (the watcher itself is not observable).
    private(set) var wifiConnected = false

    /// Running jobs whose transfer was suspended because Wi-Fi is required but missing. They keep their
    /// progress and are resumed when Wi-Fi returns (or the setting is switched off).
    private(set) var suspendedForWiFi: Set<String> = []

    /// Short message for the user (not enough space, folder not reachable …), shown as an alert.
    var notice: String?
    /// Episode the player has open. Its file is never deleted while it is in use.
    @ObservationIgnored private(set) var playingEpisodeID: String?
    @ObservationIgnored private var deleteAfterPlayback: Set<String> = []
    /// Below this no new download is started.
    private static let minimumFreeBytes: Int64 = 500_000_000

    // MARK: Download folder state

    /// Whether the user-picked download folder is usable right now.
    private(set) var folderState: DownloadFolderState = .notChosen
    /// Name of the picked folder (for display).
    private(set) var folderName: String?
    /// Last problem / hint about the folder (German, shown in settings and the downloads screen).
    private(set) var folderMessage: String?
    private(set) var isScanningFolder = false
    private(set) var isMovingToFolder = false
    /// Drives the one-time "choose a download folder" sheet (non-blocking, skippable).
    private(set) var showFolderPrompt = false

    /// `<picked>/AniWorld Downloads`; security-scoped access to `pickedFolder` stays open while this is set,
    /// so playback (AVPlayer) and writes can use URLs below it at any time.
    @ObservationIgnored private var folderRoot: URL?
    @ObservationIgnored private var pickedFolder: URL?
    @ObservationIgnored private var holdsFolderAccess = false
    @ObservationIgnored private var relocating: Set<String> = []
    /// Bumped whenever downloads moved into the folder; a scan that started earlier must not prune.
    @ObservationIgnored private var folderChangeCounter = 0
    private static let folderPromptDismissedKey = "downloads.folderPromptDismissed"

    init(service: AniworldService, settings: SettingsStore, library: LibraryStore? = nil,
         stats: WatchStatsStore? = nil, network: NetworkStatus? = nil) {
        self.service = service
        self.settings = settings
        self.library = library
        self.stats = stats
        self.network = network
        refill = DownloadRefill(service: service, settings: settings, library: library)
        loadIndex()
        refill.manager = self
        sessionDelegate.manager = self
        showFolderPrompt = !DownloadFolderBookmark.isStored
            && !UserDefaults.standard.bool(forKey: Self.folderPromptDismissedKey)
        activateStoredFolder()

        // Cellular access is decided per request / asset (see `begin`), so toggling the setting
        // takes effect immediately; the sessions themselves always allow it.
        let hlsConfig = URLSessionConfiguration.background(withIdentifier: Self.hlsSessionID)
        hlsConfig.sessionSendsLaunchEvents = true
        hlsConfig.isDiscretionary = false
        hlsSession = AVAssetDownloadURLSession(
            configuration: hlsConfig, assetDownloadDelegate: sessionDelegate, delegateQueue: OperationQueue.main)

        let fileConfig = URLSessionConfiguration.background(withIdentifier: Self.fileSessionID)
        fileConfig.sessionSendsLaunchEvents = true
        fileConfig.isDiscretionary = false
        fileSession = URLSession(configuration: fileConfig, delegate: sessionDelegate, delegateQueue: OperationQueue.main)

        DownloadNetworkWatcher.shared.onPathChange = { [weak self] in
            Task { @MainActor [weak self] in
                self?.networkChanged()
            }
        }
        wifiConnected = DownloadNetworkWatcher.shared.isConnectedToWiFi
        policyObserver = NotificationCenter.default.addObserver(
            forName: .downloadNetworkPolicyChanged, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.networkChanged()
            }
        }

        library?.onRemoteWatched = { [weak self] ids in
            self?.removeWatched(only: Set(ids))
            for slug in Set(ids.compactMap { WatchedDownloads.slug(ofEpisode: $0) }) { self?.refill.refill(slug) }
        }
        library?.onWatched = { [weak self] slug in self?.refill.refill(slug) }
        removeWatched()

        Task { await self.restoreTasks() }
        // Pick up downloads that are already in the folder (e.g. after a reinstall).
        rescanFolder()
        saveMissingOfflineCovers()
    }

    // MARK: Queries

    var isWaitingForWiFi: Bool {
        settings.downloadOnlyOnWiFi && !wifiConnected
    }

    /// True while this queued job cannot start because it needs Wi-Fi (global setting or "Später im WLAN laden").
    func isHeldForWiFi(_ job: DownloadJob) -> Bool {
        job.status == .queued && (isWaitingForWiFi || (job.waitsForWiFi == true && !wifiConnected))
    }

    /// The job must not use mobile data right now.
    private func mustWaitForWiFi(_ job: DownloadJob) -> Bool {
        !wifiConnected && (settings.downloadOnlyOnWiFi || job.waitsForWiFi == true)
    }

    var totalBytes: Int64 { records.reduce(Int64(0)) { $0 + $1.sizeBytes } }

    var activeJobs: [DownloadJob] {
        jobs.values.sorted { $0.addedAt < $1.addedAt }
    }

    func state(for episodeID: String) -> DownloadState {
        if records.contains(where: { $0.id == episodeID }) { return .downloaded }
        guard let job = jobs[episodeID] else { return .none }
        switch job.status {
        case .queued: return .queued
        case .active: return .downloading(job.progress)
        case .failed: return .failed(job.errorMessage ?? "Download fehlgeschlagen")
        }
    }

    /// Where the media of `record` lives. Nil for folder downloads while the folder is not accessible.
    /// Folder access stays open for the whole app run, so the returned URL is readable by AVPlayer.
    private func fileURL(for record: DownloadRecord) -> URL? {
        if record.inFolder == true {
            guard let root = folderRoot else { return nil }
            return root.appendingPathComponent(record.relativePath)
        }
        return DownloadPaths.absoluteURL(record.relativePath)
    }

    func localURL(for episode: EpisodeRef) -> URL? {
        guard let record = records.first(where: { $0.id == episode.id }),
              let url = fileURL(for: record) else { return nil }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// A stream pointing at the local file, or nil when the episode is not downloaded.
    func localStream(for episode: EpisodeRef) -> ResolvedStream? {
        guard let url = localURL(for: episode),
              let record = records.first(where: { $0.id == episode.id }) else { return nil }
        return ResolvedStream(url: url, headers: [:], hoster: "Offline", language: record.language)
    }

    // MARK: Commands

    /// `onlyOnWiFi`: the jobs wait for Wi-Fi even if "Nur im WLAN herunterladen" is off ("Später im WLAN laden").
    func download(series: SeriesSummary, episodes: [EpisodeRef], language: StreamLanguage?,
                  onlyOnWiFi: Bool = false, automatic: Bool = false) {
        let base = Date()
        var index = 0
        for episode in episodes {
            switch state(for: episode.id) {
            case .none, .failed:
                let job = DownloadJob(
                    id: episode.id, series: series, episode: episode, language: language,
                    status: .queued, progress: 0, currentHoster: nil, triedHosters: [],
                    errorMessage: nil, addedAt: base.addingTimeInterval(Double(index) * 0.001),
                    waitsForWiFi: onlyOnWiFi ? true : nil)
                jobs[episode.id] = job
                index += 1
            default:
                break
            }
        }
        saveIndex()
        pump()
        if index > 0 { saveOfflineCover(series) }
        if !automatic { refill.userStarted(series, episodes: episodes) }
    }

    func retry(_ id: String) {
        guard var job = jobs[id], job.status == .failed else { return }
        job.status = .queued
        job.progress = 0
        job.triedHosters = []
        job.errorMessage = nil
        job.hosterErrors = nil
        job.transferFailures = nil
        jobs[id] = job
        saveIndex()
        pump()
    }

    /// Cancels a queued / running / failed download.
    func cancel(_ id: String) {
        resolveTasks[id]?.cancel()
        resolveTasks[id] = nil
        compressTasks[id]?.cancel()
        compressTasks[id] = nil
        wifiOnlyTasks.remove(id)
        suspendedForWiFi.remove(id)
        let slug = jobs[id]?.series.slug
        if slug != nil { refill.removed(id) }
        jobs[id] = nil
        cancelSessionTasks(id: id)
        saveIndex()
        pump()
        if let slug { removeOfflineCoverIfUnused(slug) }
    }

    /// Told by the player which episode it has open (nil = none). Deletes what had to wait for it.
    func setPlaying(_ id: String?) {
        guard playingEpisodeID != id else { return }
        let previous = playingEpisodeID
        playingEpisodeID = id
        for waiting in deleteAfterPlayback where waiting != id {
            deleteAfterPlayback.remove(waiting)
            delete(waiting)
        }
        if let slug = previous.flatMap({ WatchedDownloads.slug(ofEpisode: $0) }) { refill.refill(slug) }
    }

    /// Whether a watched episode of this series is deleted by itself.
    func deletesWatched(seriesSlug: String) -> Bool {
        settings.autoDeleteWatchedDownloads || refill.isActive(seriesSlug)
    }

    /// "Gesehene Folgen automatisch löschen" for episodes watched on another device. `only` limits it to
    /// the episodes a sync just changed; without it everything is checked (app start, setting switched on).
    func removeWatched(only ids: Set<String>? = nil, seriesSlug: String? = nil) {
        guard let library else { return }
        let progress = library.progressByEpisode
        func applies(_ slug: String) -> Bool {
            (seriesSlug == nil || slug == seriesSlug) && deletesWatched(seriesSlug: slug)
        }
        let waiting = jobs.values.filter { $0.status != .active && applies($0.series.slug) }
            .map { WatchedDownloads.Item(id: $0.id, createdAt: $0.addedAt) }
        // A folder that is not reachable right now is left alone; the next start tries again.
        let stored = records.filter { ($0.inFolder != true || folderRoot != nil) && applies($0.series.slug) }
            .map { WatchedDownloads.Item(id: $0.id, createdAt: $0.createdAt) }
        func matches(_ id: String) -> Bool { ids?.contains(id) ?? true }
        for id in WatchedDownloads.removable(waiting, progress: progress, playing: playingEpisodeID) where matches(id) {
            cancel(id)
        }
        for id in WatchedDownloads.removable(stored, progress: progress, playing: playingEpisodeID) where matches(id) {
            delete(id)
        }
    }

    /// Deletes a finished download from disk.
    func delete(_ id: String) {
        if jobs[id] != nil { cancel(id) }
        guard let record = records.first(where: { $0.id == id }) else { return }
        if id == playingEpisodeID {
            deleteAfterPlayback.insert(id)
            notice = "Die Folge läuft gerade. Der Download wird gelöscht, sobald du sie beendest."
            return
        }
        if record.inFolder == true {
            guard let root = folderRoot else {
                notice = "Der Download-Ordner ist gerade nicht erreichbar, deshalb wurde nichts gelöscht. Wähle ihn in den Einstellungen erneut."
                return
            }
            DownloadFolderIO.removeFiles(of: record, root: root)
            folderChangeCounter += 1
        } else {
            try? FileManager.default.removeItem(at: DownloadPaths.absoluteURL(record.relativePath))
        }
        records.removeAll { $0.id == id }
        refill.removed(id)
        saveIndex()
        removeOfflineCoverIfUnused(record.series.slug)
    }

    // MARK: Offline covers

    /// Saves the series cover next to the downloads so it shows without a connection.
    private func saveOfflineCover(_ series: SeriesSummary) {
        let service = self.service
        Task.detached(priority: .utility) {
            await OfflineCoverStore.shared.save(series, service: service)
        }
    }

    /// Saves missing covers for all series with downloads (e.g. downloaded before covers were kept).
    private func saveMissingOfflineCovers() {
        var seen = Set<String>()
        let series = records.map(\.series) + jobs.values.map(\.series)
        for item in series where seen.insert(item.slug).inserted {
            if OfflineCoverStore.shared.fileURL(for: item.slug) == nil { saveOfflineCover(item) }
        }
    }

    private func removeOfflineCoverIfUnused(_ slug: String) {
        if !hasDownloads(seriesSlug: slug) { OfflineCoverStore.shared.remove(slug: slug) }
    }

    /// Deleting everything also ends the refilling, otherwise the series would come straight back.
    func deleteAll(seriesSlug: String) {
        refill.deactivate(seriesSlug)
        let activeJobIDs = jobs.values.filter { $0.series.slug == seriesSlug }.map { $0.id }
        for id in activeJobIDs { cancel(id) }
        let ids = records.filter { $0.series.slug == seriesSlug }.map { $0.id }
        for id in ids { delete(id) }
    }

    /// Finished downloads of a series and season (nil = all), optionally only the watched ones.
    func finished(seriesSlug: String? = nil, season: Int? = nil, watchedOnly: Bool = false) -> [DownloadRecord] {
        let found = records.filter {
            (seriesSlug == nil || $0.series.slug == seriesSlug) && (season == nil || $0.episode.season == season)
        }
        guard watchedOnly else { return found }
        let watched = Set(WatchedDownloads.watched(found.map(\.id), progress: library?.progressByEpisode ?? [:]))
        return found.filter { watched.contains($0.id) }
    }

    /// "Gesehene löschen" by hand. Waiting and running downloads stay: they were started on purpose.
    func deleteWatched(seriesSlug: String? = nil, season: Int? = nil) {
        for record in finished(seriesSlug: seriesSlug, season: season, watchedOnly: true) { delete(record.id) }
    }

    /// Deletes all downloads of a specific season.
    func deleteSeason(seriesSlug: String, season: Int) {
        if season > 0 { refill.deactivate(seriesSlug) }
        let activeJobIDs = jobs.values.filter { $0.series.slug == seriesSlug && $0.episode.season == season }.map { $0.id }
        for id in activeJobIDs { cancel(id) }
        let ids = records.filter { $0.series.slug == seriesSlug && $0.episode.season == season }.map { $0.id }
        for id in ids { delete(id) }
    }

    /// Deletes all downloaded episodes across all series.
    func deleteAll() {
        refill.deactivateAll()
        let activeJobIDs = Array(jobs.keys)
        for id in activeJobIDs { cancel(id) }
        for record in records { delete(record.id) }
    }

    func hasDownloads(seriesSlug: String) -> Bool {
        records.contains { $0.series.slug == seriesSlug } || jobs.values.contains { $0.series.slug == seriesSlug }
    }

    func hasDownloads(in episodes: [EpisodeRef]) -> Bool {
        let ids = Set(episodes.map(\.id))
        return records.contains { ids.contains($0.id) } || jobs.values.contains { ids.contains($0.id) }
    }

    // MARK: Queue

    /// Called when the network path or the "only Wi-Fi" setting changed.
    private func networkChanged() {
        wifiConnected = DownloadNetworkWatcher.shared.isConnectedToWiFi
        enforceNetworkPolicy()
        pump()
    }

    /// With "only Wi-Fi" on and no Wi-Fi: suspend transfers that could use cellular data (progress is kept);
    /// they are resumed as soon as Wi-Fi is back or the setting is off. Only when a task can't be found the
    /// job is requeued. Plain file downloads started with a Wi-Fi-only request pause on their own.
    private func enforceNetworkPolicy() {
        guard restored else { return }
        let toSuspend = jobs.values.filter {
            $0.status == .active && $0.isCompressing != true
                && !wifiOnlyTasks.contains($0.id) && !suspendedForWiFi.contains($0.id)
                && mustWaitForWiFi($0)
        }.map { $0.id }
        if !toSuspend.isEmpty {
            Task { [weak self] in await self?.suspendForWiFi(toSuspend) }
        }
        let toResume = suspendedForWiFi.filter { id in
            jobs[id].map { !mustWaitForWiFi($0) } ?? true
        }
        if !toResume.isEmpty {
            Task { [weak self] in await self?.resumeAfterWiFi(toResume) }
        }
    }

    private func allSessionTasks() async -> [URLSessionTask] {
        var all: [URLSessionTask] = []
        if let hlsSession { all.append(contentsOf: await hlsSession.allTasks) }
        if let fileSession { all.append(contentsOf: await fileSession.allTasks) }
        return all
    }

    private func suspendForWiFi(_ ids: [String]) async {
        let tasks = await allSessionTasks()
        // The situation may have changed while we were waiting for the task list.
        for id in ids {
            guard let job = jobs[id], job.status == .active, job.isCompressing != true,
                  mustWaitForWiFi(job),
                  !wifiOnlyTasks.contains(id), !suspendedForWiFi.contains(id) else { continue }
            let matching = tasks.filter { $0.taskDescription == id }
            if matching.isEmpty {
                requeue(id)
            } else {
                for task in matching { task.suspend() }
                suspendedForWiFi.insert(id)
            }
        }
        pump()
    }

    private func resumeAfterWiFi(_ ids: Set<String>) async {
        let tasks = await allSessionTasks()
        for id in ids where suspendedForWiFi.contains(id) {
            if let job = jobs[id], mustWaitForWiFi(job) { continue }
            for task in tasks where task.taskDescription == id { task.resume() }
            suspendedForWiFi.remove(id)
        }
        pump()
    }

    private func requeue(_ id: String) {
        guard var job = jobs[id] else { return }
        resolveTasks[id]?.cancel()
        resolveTasks[id] = nil
        wifiOnlyTasks.remove(id)
        suspendedForWiFi.remove(id)
        job.status = .queued
        job.progress = 0
        job.currentHoster = nil
        jobs[id] = job
        cancelSessionTasks(id: id)
        saveIndex()
    }

    private func pump() {
        guard restored else { return }
        if isWaitingForWiFi { return }
        var running = jobs.values.filter { $0.status == .active }.count
        let queued = jobs.values.filter {
            $0.status == .queued && !cancelling.contains($0.id) && !isHeldForWiFi($0)
        }
            .sorted { $0.addedAt < $1.addedAt }
        if running < Self.maxConcurrent, !queued.isEmpty, let free = Self.freeBytes(), free < Self.minimumFreeBytes {
            for job in queued {
                var failed = job
                failed.status = .failed
                failed.errorMessage = "Zu wenig Speicherplatz"
                jobs[job.id] = failed
            }
            saveIndex()
            notice = "Auf dem Gerät sind nur noch \(DownloadFormat.bytes(free)) frei. Schaffe Platz und starte die Downloads dann erneut."
            return
        }
        for job in queued {
            if running >= Self.maxConcurrent { break }
            start(job.id)
            running += 1
        }
    }

    /// Free space for downloads, nil if unknown.
    private static func freeBytes() -> Int64? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        guard let values = try? DownloadPaths.directory.resourceValues(forKeys: keys) else { return nil }
        // Includes what iOS can clear on demand; 0 means iOS could not tell.
        if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        return values.volumeAvailableCapacity.map { Int64($0) }
    }

    private func start(_ id: String) {
        guard var job = jobs[id] else { return }
        job.status = .active
        job.progress = 0
        job.errorMessage = nil
        jobs[id] = job
        saveIndex()
        resolveTasks[id] = Task { [weak self] in
            await self?.resolveAndStart(id)
        }
    }

    private func resolveAndStart(_ id: String) async {
        guard let job = jobs[id] else { return }
        do {
            let hosters = try await service.hosters(for: job.episode)
            guard !hosters.isEmpty else { throw AniworldError.noPlayableStream }
            let prefs = settings.streamPreferences
            let languages = service.availableLanguages(hosters, preferences: prefs)
            var chosen: StreamLanguage?
            if let wanted = job.language, languages.contains(wanted) {
                chosen = wanted
            } else {
                chosen = languages.first
            }
            let stream = try await service.resolveStream(
                hosters: hosters, language: chosen, preferences: prefs,
                verify: settings.verifyStreams, excluding: Set(job.triedHosters))
            try Task.checkCancellation()
            guard jobs[id]?.status == .active else { return }
            begin(stream: stream, language: stream.language ?? chosen, id: id)
        } catch {
            if Task.isCancelled || error is CancellationError { return }
            if let a = error as? AniworldError, a == .cancelled { return }
            // After transfer errors the resolver only reports "no stream" because the failed hosters are
            // excluded; show the real transfer errors instead.
            if let a = error as? AniworldError, a == .noPlayableStream,
               let summary = jobs[id].flatMap(Self.transferErrorSummary) {
                markFailed(id: id, message: summary)
                return
            }
            EventLog.shared.add("Download fand keinen Stream", error: error)
            markFailed(id: id, message: Self.message(for: error))
        }
    }

    /// "Download fehlgeschlagen – Vidmoly: <error>" from the recorded transfer errors, nil if there are none.
    private static func transferErrorSummary(_ job: DownloadJob) -> String? {
        guard let errors = job.hosterErrors, !errors.isEmpty else { return nil }
        let parts = errors.keys.sorted().map { "\($0): \(errors[$0] ?? "")" }
        return "Download fehlgeschlagen – " + parts.joined(separator: " · ")
    }

    private func begin(stream: ResolvedStream, language: StreamLanguage?, id: String) {
        guard var job = jobs[id] else { return }
        EventLog.shared.add("Download startet", hoster: stream.hoster)
        job.currentHoster = stream.hoster
        job.language = language
        jobs[id] = job
        saveIndex()

        let title = "\(job.series.title) – \(job.episode.code)"
        let ext = stream.url.pathExtension.lowercased()
        if ext == "mp4" || ext == "m4v" {
            var request = URLRequest(url: stream.url)
            for (key, value) in stream.headers {
                request.setValue(value, forHTTPHeaderField: key)
            }
            let wifiOnly = settings.downloadOnlyOnWiFi || job.waitsForWiFi == true
            request.allowsCellularAccess = !wifiOnly
            request.allowsExpensiveNetworkAccess = !wifiOnly
            if wifiOnly { wifiOnlyTasks.insert(id) } else { wifiOnlyTasks.remove(id) }
            guard let session = fileSession else {
                markFailed(id: id, message: "Download-Sitzung nicht verfügbar")
                return
            }
            let task = session.downloadTask(with: request)
            task.taskDescription = id
            task.resume()
        } else {
            wifiOnlyTasks.remove(id)
            let asset = AVURLAsset(url: stream.url, options: [
                "AVURLAssetHTTPHeaderFieldsKey": stream.headers,
                AVURLAssetAllowsCellularAccessKey: !(settings.downloadOnlyOnWiFi || job.waitsForWiFi == true),
                AVURLAssetAllowsExpensiveNetworkAccessKey: !(settings.downloadOnlyOnWiFi || job.waitsForWiFi == true)
            ])
            guard let session = hlsSession,
                  let task = session.makeAssetDownloadTask(
                    asset: asset, assetTitle: title, assetArtworkData: nil, options: nil) else {
                markFailed(id: id, message: "Download konnte nicht gestartet werden")
                return
            }
            task.taskDescription = id
            task.resume()
        }
    }

    private func cancelSessionTasks(id: String) {
        cancelling.insert(id)
        Task { [weak self] in
            guard let self else { return }
            var all: [URLSessionTask] = []
            if let hlsSession = self.hlsSession { all.append(contentsOf: await hlsSession.allTasks) }
            if let fileSession = self.fileSession { all.append(contentsOf: await fileSession.allTasks) }
            for task in all where task.taskDescription == id {
                task.cancel()
            }
            self.cancelling.remove(id)
            self.pump()
        }
    }

    // MARK: Callbacks from the session delegate

    /// Statistics: bytes loaded by a download, attributed to the network type of this moment.
    func noteDownloadBytes(_ bytes: Int64) {
        let mobile: Bool = network?.usesMobileData ?? !DownloadNetworkWatcher.shared.isConnectedToWiFi
        stats?.addDownloadBytes(bytes, cellular: mobile)
    }

    func updateProgress(id: String, fraction: Double) {
        guard var job = jobs[id], job.status == .active else { return }
        job.progress = max(0, min(1, fraction))
        jobs[id] = job
    }

    func finished(id: String, location: URL, kind: DownloadKind) {
        guard let job = jobs[id] else {
            // Cancelled meanwhile: drop the data.
            try? FileManager.default.removeItem(at: location)
            return
        }
        resolveTasks[id] = nil
        wifiOnlyTasks.remove(id)
        suspendedForWiFi.remove(id)

        // Plain mp4 files can be re-encoded on the device. The job stays visible as "active"
        // (no record yet), so the original file can never be played while it is being replaced.
        guard kind == .file, settings.compressDownloads else {
            completeFinish(id: id, location: location, kind: kind, compressionLabel: nil)
            return
        }
        var compressing = job
        compressing.progress = 1
        compressing.isCompressing = true
        jobs[id] = compressing
        saveIndex()

        let quality = settings.downloadQuality
        let background = BackgroundTaskBox()
        background.id = UIApplication.shared.beginBackgroundTask(withName: "DownloadCompression") { [weak self] in
            // Out of background time: abort the export, the original file is kept.
            MainActor.assumeIsolated {
                self?.compressTasks[id]?.cancel()
                UIApplication.shared.endBackgroundTask(background.id)
                background.id = .invalid
            }
        }
        compressTasks[id] = Task { [weak self] in
            let result = await Self.compress(source: location, quality: quality)
            guard let self else { return }
            if background.id != .invalid {
                UIApplication.shared.endBackgroundTask(background.id)
                background.id = .invalid
            }
            self.compressTasks[id] = nil
            guard self.jobs[id] != nil else {
                // Cancelled by the user while compressing: drop the data.
                try? FileManager.default.removeItem(at: location)
                return
            }
            self.completeFinish(id: id, location: location, kind: kind, compressionLabel: result)
        }
    }

    /// Turns the finished transfer into a visible, playable record.
    private func completeFinish(id: String, location: URL, kind: DownloadKind, compressionLabel: String?) {
        guard let job = jobs[id] else {
            try? FileManager.default.removeItem(at: location)
            return
        }
        let record = DownloadRecord(
            id: id, series: job.series, episode: job.episode, language: job.language,
            hoster: job.currentHoster ?? "", relativePath: DownloadPaths.relativePath(for: location),
            kind: kind, sizeBytes: 0, createdAt: Date(), isCompressed: compressionLabel != nil,
            compressionLabel: compressionLabel)
        guard let root = folderRoot else {
            publish(record, kind: kind, sizeKnown: false)
            return
        }
        // A download folder is chosen: move the file there and write its manifest before the episode shows
        // up as downloaded (the job stays visible meanwhile).
        Task { [weak self] in
            let stored: DownloadRecord? = await Task.detached(priority: .utility) { () -> DownloadRecord? in
                var sized = record
                sized.sizeBytes = DownloadPaths.diskSize(of: location)
                return DownloadFolderIO.store(record: sized, source: location, root: root)
            }.value
            guard let self else { return }
            guard self.jobs[id] != nil else {
                // Cancelled by the user meanwhile: drop the data.
                if let stored {
                    DownloadFolderIO.removeFiles(of: stored, root: root)
                } else {
                    try? FileManager.default.removeItem(at: location)
                }
                return
            }
            if let stored {
                self.folderChangeCounter += 1
                self.publish(stored, kind: kind, sizeKnown: true)
            } else {
                self.folderMessage = "Ein Download konnte nicht im Download-Ordner gespeichert werden und liegt vorerst in der App. Du kannst ihn in den Einstellungen verschieben."
                self.publish(record, kind: kind, sizeKnown: false)
            }
        }
    }

    /// Makes a finished download visible in the list.
    private func publish(_ record: DownloadRecord, kind: DownloadKind, sizeKnown: Bool) {
        let id = record.id
        records.removeAll { $0.id == id }
        records.append(record)
        EventLog.shared.add("Download fertig")
        jobs[id] = nil
        saveIndex()
        pump()

        if sizeKnown {
            // File downloads are counted while they run; an HLS package only reports its final size.
            if kind == .hls { noteDownloadBytes(record.sizeBytes) }
            return
        }
        guard let location = fileURL(for: record) else { return }
        Task { [weak self] in
            let size = await Task.detached(priority: .utility) { DownloadPaths.diskSize(of: location) }.value
            self?.setSize(size, id: id)
            if kind == .hls { self?.noteDownloadBytes(size) }
        }
    }

    // MARK: Download folder

    /// Number of downloads still stored inside the app container.
    var containerRecordCount: Int {
        records.filter { $0.inFolder != true }.count
    }

    /// Resolves the stored bookmark, starts security-scoped access and keeps it open.
    private func activateStoredFolder() {
        deactivateFolder()
        guard DownloadFolderBookmark.isStored else {
            folderState = .notChosen
            return
        }
        guard let picked = DownloadFolderBookmark.resolve() else {
            folderState = .unavailable
            folderMessage = "Der gewählte Download-Ordner ist nicht mehr verfügbar. Bitte wähle ihn erneut."
            return
        }
        let started = picked.startAccessingSecurityScopedResource()
        do {
            let root = try DownloadFolderIO.rootDirectory(for: picked)
            pickedFolder = picked
            holdsFolderAccess = started
            folderRoot = root
            folderName = picked.lastPathComponent
            folderState = .ready
            folderMessage = nil
        } catch {
            if started { picked.stopAccessingSecurityScopedResource() }
            folderState = .unavailable
            folderMessage = (error as? LocalizedError)?.errorDescription
                ?? "Der Download-Ordner ist nicht erreichbar. Bitte wähle ihn erneut."
        }
    }

    private func deactivateFolder() {
        if holdsFolderAccess, let pickedFolder {
            pickedFolder.stopAccessingSecurityScopedResource()
        }
        holdsFolderAccess = false
        pickedFolder = nil
        folderRoot = nil
        folderName = nil
    }

    /// Called with the folder from the document picker. Returns a German error message, or nil on success.
    @discardableResult
    func setFolder(_ picked: URL) -> String? {
        let started = picked.startAccessingSecurityScopedResource()
        defer { if started { picked.stopAccessingSecurityScopedResource() } }
        if DownloadFolderIO.isCloudLocation(picked) {
            return DownloadFolderError.iCloud.errorDescription
        }
        do {
            _ = try DownloadFolderIO.rootDirectory(for: picked)
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? "Der Ordner kann nicht verwendet werden."
        }
        do {
            try DownloadFolderBookmark.save(picked)
        } catch {
            return "Der Ordner konnte nicht gemerkt werden. Bitte versuche es erneut."
        }
        // Entries of a previous folder are dropped; they are listed again if that folder is picked again.
        records.removeAll { $0.inFolder == true }
        activateStoredFolder()
        guard folderState == .ready else {
            saveIndex()
            return folderMessage ?? "Der Ordner kann nicht verwendet werden."
        }
        saveIndex()
        dismissFolderPrompt()
        rescanFolder()
        return nil
    }

    /// Stops using the folder. Its files stay untouched; the downloads disappear from the list until a folder
    /// is chosen again.
    func removeFolder() {
        DownloadFolderBookmark.clear()
        deactivateFolder()
        records.removeAll { $0.inFolder == true }
        folderState = .notChosen
        folderMessage = nil
        saveIndex()
    }

    func dismissFolderPrompt() {
        showFolderPrompt = false
        UserDefaults.standard.set(true, forKey: Self.folderPromptDismissedKey)
    }

    /// Reads the folder and merges all downloads found there into the list.
    func rescanFolder() {
        guard let root = folderRoot, !isScanningFolder else { return }
        isScanningFolder = true
        let counterAtStart = folderChangeCounter
        Task { [weak self] in
            let found: [DownloadRecord] = await Task.detached(priority: .utility) {
                DownloadFolderIO.scan(root: root)
            }.value
            guard let self else { return }
            self.mergeScanned(found, canPrune: counterAtStart == self.folderChangeCounter)
            self.isScanningFolder = false
        }
    }

    private func mergeScanned(_ found: [DownloadRecord], canPrune: Bool) {
        var changed = false
        let foundIDs = Set(found.map { $0.id })
        for item in found {
            if jobs[item.id] != nil { continue }
            if let index = records.firstIndex(where: { $0.id == item.id }) {
                if records[index].inFolder == true { continue }
                // A copy in the app container wins as long as its file exists.
                let local = DownloadPaths.absoluteURL(records[index].relativePath)
                if !FileManager.default.fileExists(atPath: local.path) {
                    records[index] = item
                    changed = true
                }
            } else {
                records.append(item)
                changed = true
            }
        }
        if canPrune && relocating.isEmpty {
            // Files that were deleted in the Files app disappear from the list.
            let before = records.count
            records.removeAll { $0.inFolder == true && !foundIDs.contains($0.id) }
            if records.count != before { changed = true }
        }
        if changed {
            saveIndex()
            saveMissingOfflineCovers()
        }
    }

    /// Moves all downloads from the app container into the folder (in the background, one after another).
    func moveExistingToFolder() {
        guard folderRoot != nil, !isMovingToFolder else { return }
        let ids = records.filter { $0.inFolder != true }.map { $0.id }
        guard !ids.isEmpty else { return }
        isMovingToFolder = true
        Task { [weak self] in
            guard let self else { return }
            var failures = 0
            for id in ids {
                let ok = await self.relocate(id: id)
                if !ok { failures += 1 }
            }
            self.isMovingToFolder = false
            self.folderMessage = failures == 0
                ? nil
                : "\(failures) Download(s) konnten nicht in den Ordner verschoben werden."
        }
    }

    private func relocate(id: String) async -> Bool {
        guard let root = folderRoot, !relocating.contains(id),
              let record = records.first(where: { $0.id == id }), record.inFolder != true else { return false }
        let source = DownloadPaths.absoluteURL(record.relativePath)
        guard FileManager.default.fileExists(atPath: source.path) else { return false }
        relocating.insert(id)
        defer { relocating.remove(id) }
        let moved: DownloadRecord? = await Task.detached(priority: .utility) { () -> DownloadRecord? in
            DownloadFolderIO.store(record: record, source: source, root: root)
        }.value
        guard let moved else { return false }
        guard let index = records.firstIndex(where: { $0.id == id }) else {
            // Deleted while moving.
            DownloadFolderIO.removeFiles(of: moved, root: root)
            return false
        }
        records[index] = moved
        folderChangeCounter += 1
        saveIndex()
        return true
    }

    /// Re-encodes `source` in place. Returns a short label ("HEVC", "720p") when the file was replaced by a
    /// smaller one, or nil when the original was kept (unsupported, failed, cancelled or not smaller).
    nonisolated private static func compress(source: URL, quality: DownloadQuality) async -> String? {
        let fm = FileManager.default
        let destination = source.deletingPathExtension().appendingPathExtension("compressed.mp4")
        try? fm.removeItem(at: destination)

        // HEVC presets keep the resolution (there is no 720p HEVC preset); the smaller sizes use H.264.
        let candidates: [String]
        switch quality {
        case .high:
            candidates = [AVAssetExportPresetHEVCHighestQuality, AVAssetExportPresetHEVC1920x1080,
                          AVAssetExportPreset1920x1080]
        case .medium:
            candidates = [AVAssetExportPreset1280x720, AVAssetExportPresetMediumQuality]
        case .low:
            candidates = [AVAssetExportPreset640x480, AVAssetExportPresetLowQuality]
        }
        let asset = AVURLAsset(url: source)
        let supported = AVAssetExportSession.exportPresets(compatibleWith: asset)
        guard let preset = candidates.first(where: { supported.contains($0) }),
              let session = AVAssetExportSession(asset: asset, presetName: preset) else { return nil }
        session.outputURL = destination
        session.outputFileType = .mp4

        await withTaskCancellationHandler {
            await session.export()
        } onCancel: {
            session.cancelExport()
        }

        guard session.status == .completed, fm.fileExists(atPath: destination.path) else {
            try? fm.removeItem(at: destination)
            return nil
        }
        // Only keep the result when it really saves space.
        guard DownloadPaths.diskSize(of: destination) < DownloadPaths.diskSize(of: source) else {
            try? fm.removeItem(at: destination)
            return nil
        }
        do {
            _ = try fm.replaceItemAt(source, withItemAt: destination)
        } catch {
            try? fm.removeItem(at: destination)
            return nil
        }
        DownloadPaths.excludeFromBackup(source)
        if preset.contains("HEVC") { return "HEVC" }
        switch quality {
        case .high: return "1080p"
        case .medium: return "720p"
        case .low: return "480p"
        }
    }

    private func setSize(_ size: Int64, id: String) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].sizeBytes = size
        saveIndex()
    }

    /// Transfer failed: try the next hoster, or give up after a few attempts.
    func failed(id: String, message: String) {
        // A job that is already compressing has a complete file; stale transfer errors must not touch it.
        guard var job = jobs[id], job.status == .active, job.isCompressing != true else { return }
        resolveTasks[id] = nil
        wifiOnlyTasks.remove(id)
        suspendedForWiFi.remove(id)
        var failures = job.transferFailures ?? [:]
        if let hoster = job.currentHoster {
            var errors = job.hosterErrors ?? [:]
            errors[hoster] = message
            job.hosterErrors = errors
            failures[hoster, default: 0] += 1
            // Often only one hoster works at all, so it gets a second try before it is skipped.
            if failures[hoster, default: 0] >= Self.maxFailuresPerHoster, !job.triedHosters.contains(hoster) {
                job.triedHosters.append(hoster)
            }
        }
        job.transferFailures = failures
        job.currentHoster = nil
        job.progress = 0
        if failures.values.reduce(0, +) < Self.maxTransferAttempts {
            job.status = .queued
            job.errorMessage = message
        } else {
            job.status = .failed
            EventLog.shared.add("Download aufgegeben", error: nil)
            job.errorMessage = Self.transferErrorSummary(job) ?? message
        }
        jobs[id] = job
        saveIndex()
        pump()
    }

    private func markFailed(id: String, message: String) {
        guard var job = jobs[id] else { return }
        resolveTasks[id] = nil
        job.status = .failed
        job.progress = 0
        job.errorMessage = message
        jobs[id] = job
        saveIndex()
        pump()
    }

    // MARK: Relaunch

    /// Reconnects to tasks of the background sessions that kept running while the app was gone.
    private func restoreTasks() async {
        var all: [URLSessionTask] = []
        if let hlsSession { all.append(contentsOf: await hlsSession.allTasks) }
        if let fileSession { all.append(contentsOf: await fileSession.allTasks) }
        var running = Set<String>()
        for task in all {
            if let id = task.taskDescription, jobs[id]?.status == .active {
                running.insert(id)
            } else {
                task.cancel()
            }
        }
        for id in Array(jobs.keys) {
            guard var job = jobs[id], job.status == .active, !running.contains(id) else { continue }
            // Also covers jobs that were compressing when the app died: they are simply downloaded again.
            job.status = .queued
            job.progress = 0
            job.isCompressing = nil
            jobs[id] = job
        }
        restored = true
        saveIndex()
        pump()
        // Tasks that were suspended before the relaunch must not run on cellular (or are resumed again).
        enforceNetworkPolicy()
        for task in all {
            guard let id = task.taskDescription, running.contains(id),
                  let job = jobs[id], !mustWaitForWiFi(job) else { continue }
            task.resume()
        }
    }

    // MARK: Persistence

    private func loadIndex() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let loaded = SafeFile.load(DownloadIndex.self, from: DownloadPaths.indexURL, decoder: decoder)
        if case .unavailable = loaded { indexUnavailable = true } else { indexUnavailable = false }
        guard case .ok(let index) = loaded else { return }
        let newer = records
        let newerJobs = jobs
        // Drop container entries whose files were purged. Folder entries are verified by the folder scan.
        records = index.records.filter {
            $0.inFolder == true
                || FileManager.default.fileExists(atPath: DownloadPaths.absoluteURL($0.relativePath).path)
        }
        var active: [String: DownloadJob] = [:]
        for job in index.jobs where !records.contains(where: { $0.id == job.id }) {
            active[job.id] = job
        }
        jobs = active.merging(newerJobs) { _, new in new }
        // Only relevant when the index was read late: what was added since then stays.
        records.removeAll { r in newer.contains { $0.id == r.id } }
        records.append(contentsOf: newer)
    }

    private func saveIndex() {
        // The index could not be opened at the start (device locked): never replace it unread.
        if indexUnavailable { loadIndex() }
        guard !indexUnavailable else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let index = DownloadIndex(records: records, jobs: Array(jobs.values))
        guard let data = try? encoder.encode(index) else { return }
        try? data.write(to: DownloadPaths.indexURL, options: .atomic)
    }

    private static func message(for error: Error) -> String {
        if let a = error as? AniworldError {
            switch a {
            case .noPlayableStream: return "Kein abspielbarer Stream gefunden"
            case .cloudflareChallenge: return "Cloudflare-Prüfung – bitte später erneut versuchen"
            case .http(let status, _): return "Serverfehler (\(status))"
            case .parsing: return "Seite konnte nicht gelesen werden"
            case .cancelled: return "Abgebrochen"
            }
        }
        return error.localizedDescription
    }
}
