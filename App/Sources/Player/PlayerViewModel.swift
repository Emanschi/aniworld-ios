import AVFoundation
import Foundation
import MediaPlayer
import Observation
import UIKit
import AniworldKit

/// Skip button offered by the player (Netflix-style), see `PlayerViewModel.skipPill`.
struct SkipPill: Equatable {
    var title: String
    /// Id of the skip segment; nil for the fixed-jump intro fallback.
    var segmentId: String?
}

/// Drives one player screen: resolves a stream, owns the `AVPlayer`, saves progress,
/// handles hoster/language switching, hoster fallback and autoplay of the next episode.
@MainActor
@Observable
final class PlayerViewModel {
    enum State: Equatable {
        case loading(String)
        case playing
        case error(String)
    }

    // Observed by the UI
    var state: State = .loading("Lade Hoster…")
    var series: SeriesSummary
    var episode: EpisodeRef
    var seasonEpisodes: [EpisodeRef]
    var currentLanguage: StreamLanguage?
    var currentHoster: String?
    var availableLanguages: [StreamLanguage] = []
    var availableHosters: [String] = []
    var position: Double = 0
    var duration: Double = 0
    var isPaused = false
    var controlsVisible = true
    var isPictureInPictureActive = false
    /// Seconds left of the autoplay countdown, nil when inactive.
    var countdown: Int?
    var hasNext = false
    /// True once an item was attached to the player (the native view is shown from then on).
    var hasItem = false
    var skipTimes: [SkipTime] = []
    var activeSkipSegment: SkipTime?
    /// Skip pill that is currently offered (intro, recap or fixed-jump fallback), nil when none.
    private(set) var skipPill: SkipPill?
    /// User-defined times that apply to the current episode (episode entry first, then season entry).
    private(set) var customSkip: CustomSkip?
    /// Shows the small "Kein Intro hinterlegt" card.
    private(set) var noIntroPromptVisible = false
    /// The user hid the "Als Nächstes" card for this episode.
    private var nextUpHiddenFor: String?
    /// Small card that offers the next episode in the last part, without starting it by itself.
    var offersNext: Bool {
        hasNext && countdown == nil && nextUpHiddenFor != episode.id
            && EpisodeProgress.offersNext(position: position, duration: duration)
    }
    /// New streak length while the "Streak verlängert" banner is shown, nil otherwise.
    private(set) var streakCelebration: Int?
    private(set) var sleepTimer: SleepTimer?
    /// "Du schaust über mobile Daten": shown (playback paused) at most once per app session.
    private(set) var cellularWarningVisible = false
    /// True while the current episode plays from a downloaded file.
    private(set) var isOfflinePlayback = false
    /// Presented when aniworld.to demands a browser verification (Cloudflare Turnstile / Altcha).
    var verificationRequest: VerificationRequest?
    /// True when the current error state is a Cloudflare / Turnstile gate that the user can verify.
    private(set) var isVerificationRequired = false
    private static var cellularWarningShownThisSession = false
    @ObservationIgnored private var celebrationTask: Task<Void, Never>?

    // Custom-UI state
    var isBuffering = false
    /// End (seconds) of the buffered range containing the current position.
    var bufferedPosition: Double = 0
    /// Playback speed; persists across episodes in this session. Change via `setPlaybackRate(_:)`.
    private(set) var playbackRate: Float = 1.0
    static let playbackRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
    var videoGravity: AVLayerVideoGravity = .resizeAspect
    var isScrubbing = false

    let player = AVPlayer()
    let pip = PictureInPictureController()
    /// Chromecast session; while active the local player stays paused and controls go to the TV.
    let cast = CastController()
    @ObservationIgnored private var currentStream: ResolvedStream?
    /// Device to cast to once the episode is loaded online (a downloaded HLS package can't be cast).
    @ObservationIgnored private var pendingCastDevice: CastDiscovery.Device?
    /// The user (or a broken download) asked for the online stream although a download exists.
    private(set) var prefersStreaming = false
    @ObservationIgnored private var nextUpAnnouncedFor: String?

    // Internals
    @ObservationIgnored private var service: AniworldService?
    @ObservationIgnored private var library: LibraryStore?
    @ObservationIgnored private var settings: SettingsStore?
    @ObservationIgnored private weak var coordinator: PlaybackCoordinator?
    @ObservationIgnored private var downloads: DownloadManager?
    @ObservationIgnored private var network: NetworkStatus?
    @ObservationIgnored private var stats: WatchStatsStore?
    @ObservationIgnored private var recorder: WatchSessionRecorder?

    @ObservationIgnored private var hosters: [HosterLink] = []
    @ObservationIgnored private var hostersEpisodeID: String?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var skipTimesTask: Task<Void, Never>?
    /// Times from the bundled database for the current episode.
    @ObservationIgnored private var databaseSkipTimes: [SkipTime] = []
    @ObservationIgnored private var skipLookupDone = false
    @ObservationIgnored private var introPromptHandledFor: String?
    @ObservationIgnored private var autoSkippedIds: Set<String> = []
    /// Segments already skipped by the user for `skipStateEpisodeID` (pill stays hidden for them).
    @ObservationIgnored private var skippedSegmentIds: Set<String> = []
    @ObservationIgnored private var fixedIntroSkipUsed = false
    @ObservationIgnored private var skipInFlight = false
    @ObservationIgnored private var skipStateEpisodeID: String?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?
    /// Last time the player stopped without `pause()` being called (e.g. by iOS for a phone call).
    @ObservationIgnored private var pausedBySystemAt = Date.distantPast
    @ObservationIgnored private var pausedByUser = false
    @ObservationIgnored private var resumeAfterInterruption = false
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var timeControlObservation: NSKeyValueObservation?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var failObserver: NSObjectProtocol?
    @ObservationIgnored private var triedHosters: Set<String> = []
    @ObservationIgnored private var autoFallbackUsed = false
    @ObservationIgnored private var hasAutoPromptedVerification = false
    @ObservationIgnored private var lastRequestedLanguage: StreamLanguage?
    @ObservationIgnored private var lastExcludedHosters: Set<String> = []
    @ObservationIgnored private var readyHandled = false
    @ObservationIgnored private var readyForSaving = false
    @ObservationIgnored private var pendingStart: Double = 0
    @ObservationIgnored private var tickCount = 0
    /// Sum of `numberOfBytesTransferred` of the current item's access log at the last sample.
    @ObservationIgnored private var lastLoggedBytes: Int64 = 0
    /// The current episode was watched to the end in this session (same rule as the library).
    @ObservationIgnored private var watchedThisSession = false
    @ObservationIgnored private var nextInfo: (EpisodeRef, [EpisodeRef])?
    @ObservationIgnored private var isShutdown = false
    @ObservationIgnored private var attached = false
    @ObservationIgnored private var bufferEmptyObservation: NSKeyValueObservation?
    @ObservationIgnored private var nowPlaying: NowPlayingController?
    @ObservationIgnored private var scrubWasPlaying = false
    @ObservationIgnored private var lastScrubSeek = Date.distantPast
    /// Position at the previous tick; `isAdvancing` is true while playback time really moves forward.
    /// AVPlayer can leave `isPlaybackBufferEmpty` stuck at true after seeking although video plays.
    @ObservationIgnored private var lastTickSeconds = Double.nan
    @ObservationIgnored private var isAdvancing = false
    @ObservationIgnored private let initialSession: PlaybackSession

    init(session: PlaybackSession) {
        self.initialSession = session
        self.series = session.series
        self.episode = session.episode
        self.seasonEpisodes = session.seasonEpisodes
        self.currentLanguage = session.language
    }

    /// Own intro length for this episode or series, nil when the standard applies.
    var ownIntroLength: IntroLength? {
        library?.introLength(seriesSlug: series.slug, season: episode.season, episode: episode.number)
    }

    /// How far "Intro überspringen" jumps: episode, then series, then the standard length.
    var introSkipSeconds: Int { ownIntroLength?.seconds ?? IntroLength.standard }

    func saveIntroLength(_ seconds: Int, wholeSeries: Bool) {
        guard let library else { return }
        if wholeSeries {
            // Must not stay hidden behind an older entry for this episode.
            library.removeIntroLength(key: IntroLength.key(seriesSlug: series.slug, season: episode.season,
                                                           episode: episode.number))
        }
        library.setIntroLength(IntroLength(
            seriesSlug: series.slug, season: wholeSeries ? nil : episode.season,
            episode: wholeSeries ? nil : episode.number, seconds: seconds, updatedAt: Date()))
        noIntroPromptVisible = false
        introPromptHandledFor = episode.id
        fixedIntroSkipUsed = false
    }

    func removeIntroLength() {
        guard let current = ownIntroLength else { return }
        library?.removeIntroLength(key: current.key)
    }

    // MARK: Lifecycle

    func attach(service: AniworldService, library: LibraryStore, settings: SettingsStore,
                coordinator: PlaybackCoordinator, downloads: DownloadManager? = nil,
                stats: WatchStatsStore? = nil, network: NetworkStatus? = nil) {
        guard !attached else { return }
        attached = true
        self.service = service
        self.library = library
        self.settings = settings
        self.coordinator = coordinator
        self.downloads = downloads
        self.stats = stats
        self.network = network
        if let stats {
            let recorder = WatchSessionRecorder(store: stats)
            recorder.onStreakExtended = { [weak self] days in self?.celebrateStreak(days) }
            self.recorder = recorder
        }

        CastStreamProxy.shared.onUpstreamBytes = { [weak self] bytes in
            Task { @MainActor in self?.noteCastBytes(bytes) }
        }
        cast.onStatus = { [weak self] status in self?.castStatusChanged(status) }
        cast.onFinished = { [weak self] in self?.castDidFinish() }
        cast.onEnded = { [weak self] last in self?.castDidEnd(at: last) }

        player.defaultRate = playbackRate
        pip.onActiveChange = { [weak self] active in self?.pipActiveChanged(active) }
        pip.onRestoreRequested = { [weak self] in self?.coordinator?.isMinimized = false }
        nowPlaying = NowPlayingController(handlers: .init(
            play: { [weak self] in self?.play() },
            pause: { [weak self] in self?.pause() },
            togglePlayPause: { [weak self] in self?.togglePlayPause() },
            skip: { [weak self] delta in self?.seek(by: delta) },
            seek: { [weak self] seconds in self?.seek(to: seconds) },
            next: { [weak self] in self?.playNext() }))

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time, fromCast: false) }
        }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            let options = AVAudioSession.InterruptionOptions(
                rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            MainActor.assumeIsolated { self?.audioInterrupted(type, shouldResume: options.contains(.shouldResume)) }
        }
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor in self?.timeControlChanged(status: status) }
        }
    }

    func start() {
        configureAudioSession()
        downloads?.setPlaying(episode.id)
        beginLoad(startAt: initialSession.startAt, language: initialSession.language, excluding: [])
    }

    /// Saves progress and releases the player. Idempotent.
    func shutdown() {
        guard !isShutdown else { return }
        saveProgress()
        library?.flush()
        sampleDataUsage()
        recorder?.clear()
        isShutdown = true
        generation += 1
        loadTask?.cancel()
        countdownTask?.cancel()
        skipTimesTask?.cancel()
        celebrationTask?.cancel()
        cast.shutdown()
        removeItemObservers()
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        interruptionObserver = nil
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        timeControlObservation = nil
        bufferEmptyObservation = nil
        nowPlaying?.teardown()
        nowPlaying = nil
        pip.stop()
        player.pause()
        player.replaceCurrentItem(with: nil)
        // The file is no longer in use: delete it now if it was watched.
        downloads?.setPlaying(nil)
        deleteWatchedDownloadIfNeeded(episodeID: episode.id)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Picture in Picture started/stopped. Starting minimizes the full-screen player so the user can
    /// browse; stopping via "back to app" restores it, stopping via X ends the playback.
    private func pipActiveChanged(_ active: Bool) {
        isPictureInPictureActive = active
        guard !isShutdown, let coordinator else { return }
        if active {
            coordinator.isMinimized = true
        } else if coordinator.isMinimized {
            if pip.restoreRequested {
                coordinator.isMinimized = false
            } else {
                close()
            }
        }
    }

    func close() {
        shutdown()
        coordinator?.dismiss()
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
        player.allowsExternalPlayback = true
    }

    /// Phone call, alarm, Siri: iOS stops the sound. Continue afterwards if the episode was running and iOS
    /// says so (it doesn't if the user started other audio meanwhile).
    private func audioInterrupted(_ type: AVAudioSession.InterruptionType?, shouldResume: Bool) {
        guard !isShutdown else { return }
        switch type {
        case .began:
            // The player may already be stopped when this arrives.
            let wasRunning = player.timeControlStatus != .paused
                || Date().timeIntervalSince(pausedBySystemAt) < 1.5
            resumeAfterInterruption = wasRunning && !cast.isActive && state == .playing
            if !cast.isActive { saveProgress() }
        case .ended:
            try? AVAudioSession.sharedInstance().setActive(true)
            if cast.isActive {
                cast.restartKeepAlive()
            } else if resumeAfterInterruption && shouldResume {
                play()
            }
            resumeAfterInterruption = false
            updateNowPlaying()
        default:
            break
        }
    }

    // MARK: Loading

    private func beginLoad(startAt: Double?, language: StreamLanguage?, excluding: Set<String>) {
        guard !isShutdown else { return }
        loadTask?.cancel()
        countdownTask?.cancel()
        skipTimesTask?.cancel()
        countdown = nil
        skipTimes = []
        databaseSkipTimes = []
        skipLookupDone = false
        customSkip = nil
        noIntroPromptVisible = false
        activeSkipSegment = nil
        autoSkippedIds = []
        recomputeSkipTimes()
        generation += 1
        let gen = generation
        isScrubbing = false
        player.pause()
        readyForSaving = false
        isVerificationRequired = false
        lastRequestedLanguage = language
        lastExcludedHosters = excluding
        state = .loading("Lade Hoster…")
        loadTask = Task { [weak self] in
            await self?.runLoad(gen: gen, startAt: startAt, language: language, excluding: excluding)
        }
    }

    /// Looks up built-in intro times for the current episode (currently none; own times are merged in
    /// `recomputeSkipTimes()`).
    private func loadSkipTimes(service: AniworldService, gen: Int) {
        skipTimesTask = Task { [weak self, series, episode] in
            guard let self else { return }
            let times = await service.skipTimes(
                seriesTitle: series.title,
                seriesSlug: series.slug,
                season: episode.season,
                episode: episode.number
            )
            guard gen == self.generation, !Task.isCancelled else { return }
            self.databaseSkipTimes = times
            self.skipLookupDone = true
            self.recomputeSkipTimes()
            self.evaluateIntroPrompt()
        }
    }

    private func runLoad(gen: Int, startAt: Double?, language: StreamLanguage?, excluding: Set<String>) async {
        guard let service, let library, let settings else { return }
        // Downloaded episodes play from disk, no hoster resolution needed – unless streaming was chosen or
        // the episode goes to the TV and is an HLS package, which only AVPlayer can read.
        let forCast = cast.isActive || pendingCastDevice != nil
        if !prefersStreaming, let local = downloads?.localStream(for: episode),
           !(forCast && Self.isPackage(local)) {
            guard gen == generation else { return }
            availableLanguages = []
            availableHosters = []
            loadSkipTimes(service: service, gen: gen)
            attach(stream: local, language: local.language, start: startAt ?? savedStartPosition(), gen: gen,
                   offline: true)
            return
        }
        do {
            if hostersEpisodeID != episode.id || hosters.isEmpty {
                hosters = []
                let fetched = try await service.hosters(for: episode)
                guard gen == generation else { return }
                hosters = fetched
                hostersEpisodeID = episode.id
            }
            guard !hosters.isEmpty else { throw AniworldError.noPlayableStream }

            let prefs = settings.streamPreferences
            let languages = service.availableLanguages(hosters, preferences: prefs)
            availableLanguages = languages
            var chosen: StreamLanguage?
            for candidate in [language, library.preferredLanguage(seriesSlug: series.slug)] {
                if let c = candidate, languages.contains(c) { chosen = c; break }
            }
            if chosen == nil { chosen = languages.first }
            lastRequestedLanguage = chosen
            availableHosters = Self.uniqueNames(hosters.filter { chosen == nil || $0.language == chosen })

            state = .loading(settings.verifyStreams ? "Prüfe Hoster…" : "Löse Stream auf…")
            let stream = try await service.resolveStream(
                hosters: hosters, language: chosen, preferences: prefs,
                verify: settings.verifyStreams, excluding: excluding)
            guard gen == generation else { return }

            loadSkipTimes(service: service, gen: gen)

            let start = startAt ?? savedStartPosition()
            attach(stream: stream, language: stream.language ?? chosen, start: start, gen: gen)
        } catch {
            guard gen == generation, !Task.isCancelled, !(error is CancellationError) else { return }
            if let a = error as? AniworldError, a == .cancelled { return }
            EventLog.shared.add("Folge konnte nicht geladen werden", error: error)
            if let a = error as? AniworldError, case .cloudflareChallenge = a {
                isVerificationRequired = true
                state = .error(Self.message(for: error))
                if !hasAutoPromptedVerification, coordinator?.isMinimized != true {
                    hasAutoPromptedVerification = true
                    openVerification()
                }
                return
            }
            isVerificationRequired = false
            state = .error(Self.message(for: error))
        }
    }

    // MARK: Download or stream

    /// The current episode is downloaded and its file is available.
    var hasDownload: Bool { downloads?.localURL(for: episode) != nil }

    /// Switches the running episode between its download and the online stream; the position is kept.
    func playFromDownload(_ useDownload: Bool) {
        guard useDownload == !isOfflinePlayback else { return }
        saveProgress()
        prefersStreaming = !useDownload
        triedHosters = []
        autoFallbackUsed = false
        beginLoad(startAt: resumePosition(), language: currentLanguage, excluding: [])
    }

    private static func isPackage(_ stream: ResolvedStream) -> Bool {
        stream.url.isFileURL && stream.url.pathExtension.lowercased() == "movpkg"
    }

    private static func uniqueNames(_ links: [HosterLink]) -> [String] {
        var seen = Set<String>()
        return links.map(\.name).filter { seen.insert($0).inserted }
    }

    private func savedStartPosition() -> Double {
        guard let p = library?.progress(for: episode), p.duration > 0, !p.watched else { return 0 }
        if p.position > 5 && p.fraction < 0.95 { return p.position }
        return 0
    }

    private func attach(stream: ResolvedStream, language: StreamLanguage?, start: Double, gen: Int,
                        offline: Bool = false) {
        sampleDataUsage()
        lastLoggedBytes = 0
        if offline { EventLog.shared.add("Wiedergabe startet (Download)") } else { EventLog.shared.add("Wiedergabe startet", hoster: stream.hoster) }
        removeItemObservers()
        recorder?.prepare(WatchSessionRecorder.Context(
            series: series, episode: episode, language: language ?? stream.language,
            hoster: stream.hoster, offline: offline))
        rememberSeriesMeta()
        let asset = AVURLAsset(url: stream.url, options: ["AVURLAssetHTTPHeaderFieldsKey": stream.headers])
        let item = AVPlayerItem(asset: asset)
        item.externalMetadata = metadata()
        isOfflinePlayback = offline
        if !offline { effectiveStreamQuality.apply(to: item) }

        readyHandled = false
        pendingStart = start
        currentStream = stream
        if cast.isActive {
            sendCurrentStreamToCast(start: start)
        } else if let device = pendingCastDevice {
            beginCast(to: device, stream: stream, start: start)
        }
        pendingCastDevice = nil
        currentHoster = stream.hoster
        currentLanguage = language
        position = start
        duration = 0
        tickCount = 0

        isBuffering = false
        bufferedPosition = 0
        resetProgressTracking()
        bufferEmptyObservation = item.observe(\.isPlaybackBufferEmpty, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.updateBuffering() }
        }
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let status = item.status
            let message = item.error?.localizedDescription
            if status == .failed { EventLog.shared.add("Wiedergabe fehlgeschlagen", error: item.error) }
            Task { @MainActor in self?.itemStatusChanged(status, message: message, gen: gen) }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.itemDidEnd(gen: gen) }
        }
        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
        ) { [weak self] note in
            let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            EventLog.shared.add("Wiedergabe abgebrochen", error: error)
            let message = error?.localizedDescription
            MainActor.assumeIsolated { self?.handlePlaybackFailure(message: message, gen: gen) }
        }
        player.replaceCurrentItem(with: item)
        hasItem = true
        if !offline { checkCellularWarning() }
    }

    // MARK: Streaming quality / mobile data

    /// Quality limit for the current connection type (mobile data vs. Wi-Fi).
    var effectiveStreamQuality: StreamQuality {
        guard let settings else { return .auto }
        return network?.usesMobileData == true ? settings.streamQualityCellular : settings.streamQualityWiFi
    }

    /// True if the quality limit can work: only adaptive (HLS) streams offer several qualities.
    var streamIsAdaptive: Bool {
        guard let ext = currentStream?.url.pathExtension.lowercased() else { return true }
        return ext != "mp4" && ext != "m4v"
    }

    /// Re-applies the quality limit to the running item (network type or setting changed).
    func applyStreamQuality() {
        guard !isOfflinePlayback, let item = player.currentItem else { return }
        effectiveStreamQuality.apply(to: item)
        checkCellularWarning()
    }

    /// Estimated data use of the current episode at the cellular quality, in bytes.
    var cellularEstimateBytes: Double {
        let seconds = duration > 0 ? duration : 24 * 60
        return (settings?.streamQualityCellular ?? .medium).estimatedBytes(seconds: seconds)
    }

    private func checkCellularWarning() {
        guard !isShutdown, !isOfflinePlayback, !cast.isActive, !cellularWarningVisible,
              !Self.cellularWarningShownThisSession,
              settings?.warnOnCellularStreaming == true,
              network?.usesMobileData == true else { return }
        Self.cellularWarningShownThisSession = true
        cellularWarningVisible = true
        player.pause()
    }

    /// "Weiter schauen" (and "Nicht mehr fragen", which also switches the setting off).
    func dismissCellularWarning(disableFuture: Bool = false) {
        if disableFuture { settings?.warnOnCellularStreaming = false }
        cellularWarningVisible = false
        if state == .playing, !cast.isActive { play() }
    }

    private func removeItemObservers() {
        statusObservation = nil
        bufferEmptyObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let failObserver { NotificationCenter.default.removeObserver(failObserver) }
        endObserver = nil
        failObserver = nil
    }

    private func metadata() -> [AVMetadataItem] {
        func item(_ id: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let m = AVMutableMetadataItem()
            m.identifier = id
            m.value = value as NSString
            m.extendedLanguageTag = "und"
            return m
        }
        var items = [item(.commonIdentifierTitle, "\(series.title) – \(episode.code)")]
        if !episode.title.isEmpty {
            items.append(item(.iTunesMetadataTrackSubTitle, episode.title))
        }
        return items
    }

    // MARK: Item events

    private func itemStatusChanged(_ status: AVPlayerItem.Status, message: String?, gen: Int) {
        guard gen == generation, !isShutdown else { return }
        switch status {
        case .readyToPlay:
            guard !readyHandled else { return }
            readyHandled = true
            let start = pendingStart
            Task { [weak self] in
                guard let self else { return }
                if start > 0 {
                    let target = CMTime(seconds: start, preferredTimescale: 600)
                    _ = await self.player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                }
                guard gen == self.generation, !self.isShutdown else { return }
                if let d = self.player.currentItem?.duration.seconds, d.isFinite, d > 0 { self.duration = d; self.recomputeSkipTimes() }
                EventLog.shared.add("Wiedergabe läuft")
                self.state = .playing
                self.readyForSaving = true
                self.evaluateIntroPrompt()
                // While casting the episode plays on the TV; the local item only stays ready.
                if !self.cast.isActive && !self.cellularWarningVisible { self.play() }
                self.updateNowPlaying()
                Task { await self.prepareNext() }
            }
        case .failed:
            handlePlaybackFailure(message: message, gen: gen)
        default:
            break
        }
    }

    private func handlePlaybackFailure(message: String?, gen: Int) {
        guard gen == generation, !isShutdown else { return }
        let resume = readyForSaving ? currentSeconds() : pendingStart
        if isOfflinePlayback, !prefersStreaming, network?.isOnline != false {
            // Damaged download: continue with the online stream instead of stopping.
            prefersStreaming = true
            beginLoad(startAt: resume, language: currentLanguage, excluding: [])
            return
        }
        if !autoFallbackUsed, let hoster = currentHoster {
            autoFallbackUsed = true
            triedHosters.insert(hoster)
            beginLoad(startAt: resume, language: currentLanguage, excluding: triedHosters)
        } else {
            player.pause()
            state = .error(message.map { "Die Wiedergabe ist fehlgeschlagen: \($0)" }
                           ?? "Die Wiedergabe ist fehlgeschlagen.")
        }
    }

    private func itemDidEnd(gen: Int) {
        guard gen == generation, !isShutdown else { return }
        if duration > 0 { position = duration }
        saveProgress(atEnd: true)
        recorder?.markEnded()
        if finishSleepTimerAtEpisodeEnd() { return }
        guard settings?.autoplayNext == true else { return }
        Task { [weak self] in
            guard let self else { return }
            if self.nextInfo == nil { await self.prepareNext() }
            guard gen == self.generation, self.nextInfo != nil, self.countdown == nil else { return }
            self.startCountdown()
        }
    }

    private func timeControlChanged(status: AVPlayer.TimeControlStatus) {
        guard !isShutdown else { return }
        let paused = status == .paused
        if !paused { pausedByUser = false }
        if !isScrubbing && !cast.isActive {
            isPaused = paused
            if paused {
                if !pausedByUser { pausedBySystemAt = Date() }
                saveProgress()
            }
        }
        updateBuffering()
        updateNowPlaying()
    }

    private func updateBuffering() {
        guard !isShutdown else { return }
        let waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        let emptyWhilePlaying = (player.currentItem?.isPlaybackBufferEmpty ?? false)
            && !isPaused
        // Time that really moves forward wins over stale buffer/status flags.
        let progressing = isAdvancing && player.rate > 0
        let value = (waiting || emptyWhilePlaying) && !progressing && state == .playing && !cast.isActive
        if isBuffering != value { isBuffering = value }
    }

    private func updateBufferedPosition(at now: Double) {
        guard let ranges = player.currentItem?.loadedTimeRanges else { return }
        var end = bufferedPosition
        for value in ranges {
            let r = value.timeRangeValue
            let start = r.start.seconds
            let stop = r.end.seconds
            if start.isFinite, stop.isFinite, now >= start - 0.5, now <= stop + 0.5 {
                end = stop
                break
            }
        }
        if end != bufferedPosition { bufferedPosition = end }
    }

    /// Progress tick. While casting it is driven by the receiver status (`fromCast`), otherwise by
    /// the local player's time observer; the other source is ignored.
    private func tick(_ time: CMTime, fromCast: Bool) {
        guard readyForSaving, !isShutdown, cast.isActive == fromCast else { return }
        let s = fromCast ? cast.position : time.seconds
        if s.isFinite, !isScrubbing { position = s }
        if let d = player.currentItem?.duration.seconds, d.isFinite, d > 0, d != duration { duration = d; recomputeSkipTimes() }
        if fromCast, duration <= 0, let d = cast.duration { duration = d; recomputeSkipTimes() }
        if s.isFinite, !fromCast { updateBufferedPosition(at: s) }
        if s.isFinite, lastTickSeconds.isFinite {
            let delta = s - lastTickSeconds
            isAdvancing = delta > 0.05 && delta < 3
        } else {
            isAdvancing = false
        }
        lastTickSeconds = s
        updateBuffering()
        if !fromCast, tickCount % 4 == 0 { sampleDataUsage() }

        let currentPos = s.isFinite ? s : position
        if fromCast {
            recorder?.tick(position: currentPos, duration: duration,
                           isPlaying: !cast.isPaused && !cast.isBuffering, rate: 1, remote: true)
            announceNextUpIfNeeded(position: currentPos)
        } else {
            recorder?.tick(position: currentPos, duration: duration,
                           isPlaying: player.timeControlStatus == .playing && player.rate > 0,
                           rate: Double(player.rate))
        }
        if tickSleepTimer(isPlaying: fromCast ? !cast.isPaused && !cast.isBuffering : player.timeControlStatus == .playing) { return }
        if skipStateEpisodeID != episode.id {
            skipStateEpisodeID = episode.id
            skippedSegmentIds = []
            fixedIntroSkipUsed = false
            skipInFlight = false
            autoSkippedIds = []
            skipPill = nil
        }
        var active: SkipTime?
        if settings?.enableSkipDetection == true && !skipTimes.isEmpty {
            active = skipTimes.first { seg in
                currentPos >= seg.interval.startTime && currentPos < seg.interval.endTime
            }
        }
        if let current = active, skippedSegmentIds.contains(current.skipId) {
            active = nil
        }
        if activeSkipSegment != active { activeSkipSegment = active }
        if let active {
            let shouldAuto = active.skipType.isOpening && settings?.autoSkipIntro == true
            if shouldAuto && !autoSkippedIds.contains(active.skipId) {
                autoSkippedIds.insert(active.skipId)
                skippedSegmentIds.insert(active.skipId)
                activeSkipSegment = nil
                recorder?.noteSkipped(seconds: skippedAmount(to: active.interval.endTime, from: currentPos))
                notifyCastSkip(to: active.interval.endTime)
                seek(to: active.interval.endTime)
            }
        }
        updateSkipPill(position: currentPos, active: activeSkipSegment)
        tickCount += 1
        if tickCount % 10 == 0 { saveProgress() }
        if tickCount % 2 == 0 { updateNowPlaying() }
    }

    private func updateNowPlaying() {
        guard !isShutdown, let nowPlaying else { return }
        var subtitle = episode.title.isEmpty ? episode.code : "\(episode.code) – \(episode.title)"
        // While casting, the lock screen / Control Center / AirPods follow the TV, not the paused local player.
        let casting = cast.isActive
        if casting { subtitle = "Auf \(cast.deviceName) · \(subtitle)" }
        let playing = casting ? !cast.isPaused : player.timeControlStatus != .paused
        // The time stands still while loading, but the button stays on "pause".
        let advancing = casting ? !cast.isBuffering : player.timeControlStatus == .playing
        nowPlaying.update(title: series.title, subtitle: subtitle, duration: duration,
                          elapsed: casting ? cast.position : position, rate: casting ? 1 : playbackRate,
                          isPlaying: playing, isAdvancing: advancing, hasNext: hasNext,
                          covers: [OfflineCoverStore.shared.fileURL(for: series.slug), series.coverURL].compactMap { $0 })
    }

    // MARK: Progress

    private func currentSeconds() -> Double {
        if cast.isActive { return cast.position }
        let s = player.currentTime().seconds
        return s.isFinite ? max(s, 0) : position
    }

    func saveProgress(atEnd: Bool = false) {
        guard readyForSaving, let item = player.currentItem, let library else { return }
        let dur = item.duration.seconds
        guard dur.isFinite, dur > 0 else { return }
        var pos = currentSeconds()
        if atEnd { pos = dur }
        library.updateProgress(series: series, episode: episode, language: currentLanguage,
                               position: min(pos, dur), duration: dur)
        // Only remembered here; a watched download is deleted when the user leaves the episode.
        if EpisodeProgress.isFinished(position: min(pos, dur), duration: dur) { watchedThisSession = true }
    }

    /// Smart Downloads: deletes the download of the episode being left, if it was watched.
    /// Never called while the episode is playing.
    private func deleteWatchedDownloadIfNeeded(episodeID: String) {
        guard watchedThisSession, let downloads, downloads.deletesWatched(seriesSlug: series.slug),
              downloads.state(for: episodeID) == .downloaded else { return }
        downloads.delete(episodeID)
    }

    // MARK: Next episode & autoplay

    func prepareNext() async {
        guard let coordinator else { return }
        let key = episode.id
        // Started from "Weiterschauen" etc.: the season list is empty, so load it for the episode
        // list, "previous" and the next-episode lookup.
        if !seasonEpisodes.contains(where: { $0.id == key }), let service,
           let fetched = try? await service.episodes(slug: series.slug, season: episode.season),
           key == episode.id, !isShutdown, fetched.contains(where: { $0.id == key }) {
            let ordered = fetched.sorted { $0.number < $1.number }
            seasonEpisodes = ordered
            coordinator.activeSession?.seasonEpisodes = ordered
        }
        // No connection: at least show the downloaded episodes of the season.
        if seasonEpisodes.isEmpty, let stored = coordinator.downloadedEpisodes?(series.slug) {
            seasonEpisodes = stored.filter { $0.season == episode.season }.sorted { $0.number < $1.number }
        }
        let result = await coordinator.nextEpisode(after: episode, in: series, seasonEpisodes: seasonEpisodes)
        guard key == episode.id, !isShutdown else { return }
        nextInfo = result
        hasNext = result != nil
        updateNowPlaying()
    }

    private func startCountdown() {
        countdownTask?.cancel()
        countdownTask = Task { [weak self] in
            guard let self else { return }
            var remaining = max(self.settings?.autoplayCountdown ?? 8, 1)
            self.countdown = remaining
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                remaining -= 1
                self.countdown = remaining
            }
            self.countdown = nil
            self.playNext(finished: true)
        }
    }

    /// "Ausblenden" on the "Als Nächstes" card; the countdown after the end still comes.
    func hideNextUp() { nextUpHiddenFor = episode.id }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdown = nil
    }

    /// Loads the next episode in place (same screen, new item). The current one counts as watched when it
    /// ended (`finished`) or only its last part is left; skipping ahead early doesn't mark it.
    func playNext(finished: Bool = false) {
        guard case let (next, episodes)? = nextInfo, let library else { return }
        let nearEnd = duration > 0 && (position / duration >= 0.75 || duration - position < 240)
        if finished || nearEnd {
            library.setWatched(true, episode: episode, series: series)
            watchedThisSession = true
        }
        switchEpisode(to: next, episodes: episodes, startAt: 0)
    }

    var hasPrevious: Bool {
        guard let i = seasonEpisodes.firstIndex(where: { $0.id == episode.id }) else { return false }
        return seasonEpisodes[..<i].contains { !$0.isUpcoming }
    }

    func playPrevious() {
        guard let i = seasonEpisodes.firstIndex(where: { $0.id == episode.id }),
              let previous = seasonEpisodes[..<i].last(where: { !$0.isUpcoming }) else { return }
        playEpisode(previous)
    }

    /// Switches to any released episode of `seasonEpisodes` in place.
    func playEpisode(_ episode: EpisodeRef) {
        guard episode.id != self.episode.id, !episode.isUpcoming,
              seasonEpisodes.contains(where: { $0.id == episode.id }) else { return }
        switchEpisode(to: episode, episodes: seasonEpisodes, startAt: nil)
    }

    private func switchEpisode(to next: EpisodeRef, episodes: [EpisodeRef], startAt: Double?) {
        sampleDataUsage()
        recorder?.clear()
        countdownTask?.cancel()
        countdown = nil
        saveProgress()
        let previousID = episode.id
        downloads?.setPlaying(next.id)
        deleteWatchedDownloadIfNeeded(episodeID: previousID)
        watchedThisSession = false

        episode = next
        seasonEpisodes = episodes
        nextInfo = nil
        hasNext = false
        triedHosters = []
        autoFallbackUsed = false
        hasAutoPromptedVerification = false
        prefersStreaming = false
        verificationRequest = nil
        isVerificationRequired = false
        position = 0
        duration = 0
        coordinator?.activeSession?.episode = next
        coordinator?.activeSession?.seasonEpisodes = episodes
        beginLoad(startAt: startAt, language: currentLanguage, excluding: [])
    }

    // MARK: User actions

    // MARK: Custom skip times

    /// True when an intro (custom or database) is known for the current episode.
    var hasKnownIntro: Bool {
        settings?.enableSkipDetection == true && skipTimes.contains { $0.skipType.isOpening }
    }

    /// Merges custom and database times: a custom intro replaces the one from the database. Outros are not
    /// skipped, the card for the next episode covers them.
    private func recomputeSkipTimes() {
        guard let library else { skipTimes = databaseSkipTimes; return }
        let custom = library.customSkip(seriesSlug: series.slug, season: episode.season, episode: episode.number)
        customSkip = custom
        var result = databaseSkipTimes.filter { !$0.skipType.isEnding }
        if let custom, custom.hasIntro, let s = custom.introStart, let e = custom.introEnd {
            result.removeAll { $0.skipType.isOpening }
            result.append(SkipTime(skipId: "custom-op", skipType: .op,
                                   interval: SkipInterval(startTime: s, endTime: e),
                                   episodeLength: duration))
        }
        result.sort { $0.interval.startTime < $1.interval.startTime }
        skipTimes = result
    }

    /// Shows the "Kein Intro hinterlegt" card once per episode, if nothing is known.
    private func evaluateIntroPrompt() {
        guard !isShutdown, skipLookupDone, state == .playing,
              introPromptHandledFor != episode.id,
              settings?.enableSkipDetection == true,
              library?.isSkipPromptMuted(seriesSlug: series.slug) == false,
              ownIntroLength == nil, !hasKnownIntro, position < 300 else { return }
        introPromptHandledFor = episode.id
        noIntroPromptVisible = true
    }

    func dismissIntroPrompt() {
        noIntroPromptVisible = false
    }

    func muteIntroPromptForSeries() {
        library?.muteSkipPrompt(seriesSlug: series.slug)
        noIntroPromptVisible = false
    }

    /// Saves user-defined times. `wholeSeason` stores them for the entire season.
    func saveCustomSkip(wholeSeason: Bool, introStart: Double?, introEnd: Double?) {
        guard let library else { return }
        if wholeSeason {
            // A season-wide entry must not stay hidden behind an older single-episode entry.
            library.removeCustomSkip(key: CustomSkip.key(seriesSlug: series.slug, season: episode.season,
                                                         episode: episode.number))
        }
        let entry = CustomSkip(seriesSlug: series.slug, season: episode.season,
                               episode: wholeSeason ? nil : episode.number,
                               introStart: introStart, introEnd: introEnd,
                               updatedAt: Date())
        library.setCustomSkip(entry)
        autoSkippedIds.insert("custom-op")
        noIntroPromptVisible = false
        introPromptHandledFor = episode.id
        recomputeSkipTimes()
    }

    /// Deletes the custom entry that currently applies (episode or season).
    func deleteCustomSkip() {
        guard let library, let current = customSkip else { return }
        library.removeCustomSkip(key: current.key)
        recomputeSkipTimes()
    }

    /// Times shown as defaults in the editor: custom entry, else the database intro.
    var editorDefaults: (introStart: Double?, introEnd: Double?) {
        if let custom = customSkip { return (custom.introStart, custom.introEnd) }
        let op = skipTimes.first { $0.skipType.isOpening }
        return (op?.interval.startTime, op?.interval.endTime)
    }

    /// Recomputes the pill; only assigns on change so observers are not invalidated every tick.
    private func updateSkipPill(position pos: Double, active: SkipTime?) {
        var pill: SkipPill?
        if skipInFlight || countdown != nil {
            pill = nil
        } else if let active {
            pill = SkipPill(title: active.skipType.buttonTitle, segmentId: active.skipId)
        } else if settings?.enableSkipDetection == true && !fixedIntroSkipUsed && !hasKnownIntro
                    // With an own length the intro may come late: the pill then stays with the controls.
                    && (pos < 240 || (ownIntroLength != nil && controlsVisible))
                    && duration > Double(introSkipSeconds) + 120 {
            pill = SkipPill(title: "Intro überspringen", segmentId: nil)
        }
        if pill != skipPill { skipPill = pill }
    }

    /// Called by the skip pill. Ignored while a skip is running; each segment can be skipped once.
    func skipActiveOrIntro() {
        guard !skipInFlight, let pill = skipPill else { return }
        skipInFlight = true
        skipPill = nil
        if let id = pill.segmentId {
            skippedSegmentIds.insert(id)
            autoSkippedIds.insert(id)
            let target = activeSkipSegment?.skipId == id ? activeSkipSegment?.interval.endTime : nil
            if let target {
                recorder?.noteSkipped(seconds: skippedAmount(to: target, from: currentSeconds()))
                notifyCastSkip(to: target)
            }
            activeSkipSegment = nil
            if let target {
                seek(to: target) { [weak self] in self?.skipInFlight = false }
                return
            }
            skipInFlight = false
        } else {
            fixedIntroSkipUsed = true
            recorder?.noteSkipped(seconds: Double(introSkipSeconds))
            notifyCastSkip(to: currentSeconds() + Double(introSkipSeconds))
            seek(to: currentSeconds() + Double(introSkipSeconds)) { [weak self] in self?.skipInFlight = false }
        }
    }

    func skipIntro() {
        recorder?.noteSkipped(seconds: Double(introSkipSeconds))
        notifyCastSkip(to: currentSeconds() + Double(introSkipSeconds))
        seek(to: currentSeconds() + Double(introSkipSeconds))
    }

    /// Shows a short "skipped" hint on the TV (only our own web receiver understands it).
    private func notifyCastSkip(to target: Double) {
        guard cast.isActive else { return }
        cast.sendSkip(to: target, label: "Intro übersprungen")
    }

    /// A few seconds before the end: tells the TV which episode comes next.
    private func announceNextUpIfNeeded(position pos: Double) {
        guard hasNext, settings?.autoplayNext == true, sleepTimer?.mode != .endOfEpisode, duration > 0, nextUpAnnouncedFor != episode.id,
              case let (next, _)? = nextInfo else { return }
        let remaining = duration - pos
        guard remaining > 0, remaining <= 12 else { return }
        nextUpAnnouncedFor = episode.id
        let title = next.title.isEmpty ? next.code : "\(next.code) · \(next.title)"
        cast.sendNextUp(title: title, seconds: max(Int(remaining.rounded()), 1))
    }

    private func skippedAmount(to target: Double, from current: Double) -> Double {
        let limit = duration > 0 ? min(target, duration) : target
        return max(limit - current, 0)
    }

    // MARK: Statistics

    /// Reads the bytes AVPlayer loaded for the current item (access log) since the last call and hands the
    /// delta to the recorder, attributed to the network type of this moment. The log is cumulative per
    /// event and old events can drop out, so a falling total is treated as a rollover (delta 0).
    /// Offline playback and casting (the TV loads through the proxy, see `noteCastBytes`) count nothing.
    private func sampleDataUsage() {
        guard !isOfflinePlayback, !cast.isActive, let item = player.currentItem,
              let events = item.accessLog()?.events else { return }
        var total: Int64 = 0
        for event in events where event.numberOfBytesTransferred > 0 {
            total += event.numberOfBytesTransferred
        }
        let delta: Int64 = total - lastLoggedBytes
        lastLoggedBytes = total
        guard delta > 0 else { return }
        recorder?.addBytes(delta, cellular: network?.usesMobileData == true)
    }

    /// Bytes the phone fetched for the TV through the cast proxy.
    private func noteCastBytes(_ bytes: Int) {
        guard !isShutdown, cast.isActive else { return }
        recorder?.addBytes(Int64(bytes), cellular: network?.usesMobileData == true)
    }

    /// Ends the running watch session (app in the background) and writes the statistics to disk.
    func flushStats() {
        sampleDataUsage()
        recorder?.finish()
        stats?.flush()
    }

    /// Remembers genres / age rating of the series once, so the statistics can show favourite genres.
    private func rememberSeriesMeta() {
        guard let stats, let service, !stats.hasMeta(forSlug: series.slug) else { return }
        let slug = series.slug
        Task { [weak stats] in
            if let detail = try? await service.seriesDetail(slug: slug) {
                stats?.noteSeries(detail)
            }
        }
    }

    private func clamped(_ seconds: Double) -> Double {
        var target = max(seconds, 0)
        if duration > 0 { target = min(target, max(duration - 1, 0)) }
        return target
    }

    func seek(by seconds: Double) {
        seek(to: (isScrubbing ? position : currentSeconds()) + seconds)
    }

    /// Accurate seek; the displayed position updates immediately.
    func seek(to seconds: Double, completion: (@MainActor () -> Void)? = nil) {
        let target = clamped(seconds)
        position = target
        if cast.isActive {
            cast.seek(to: target)
            updateNowPlaying()
            completion?()
            return
        }
        resetProgressTracking()
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.updateBuffering()
                self?.updateNowPlaying()
                completion?()
            }
        }
    }

    // MARK: Streak

    /// Shows the banner for a few seconds (Duolingo-style) with a success haptic.
    private func celebrateStreak(_ days: Int) {
        guard !isShutdown else { return }
        streakCelebration = days
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        celebrationTask?.cancel()
        celebrationTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled else { return }
            self?.streakCelebration = nil
        }
    }

    func dismissStreakCelebration() {
        celebrationTask?.cancel()
        streakCelebration = nil
    }

    /// A seek makes the next tick jump, so progress is unknown until two ticks after it.
    private func resetProgressTracking() {
        lastTickSeconds = .nan
        isAdvancing = false
    }

    // MARK: Playback control

    func play() {
        guard !isShutdown else { return }
        if cast.isActive {
            cast.play()
            isPaused = false
            updateNowPlaying()
            return
        }
        pausedByUser = false
        player.defaultRate = playbackRate
        player.play()
    }

    func pause() {
        if cast.isActive {
            cast.pause()
            isPaused = true
            updateNowPlaying()
            return
        }
        pausedByUser = true
        resumeAfterInterruption = false
        player.pause()
    }

    func togglePlayPause() {
        if cast.isActive {
            if cast.isPaused { play() } else { pause() }
            return
        }
        if player.timeControlStatus == .paused { play() } else { pause() }
    }

    // MARK: Sleep timer

    /// The standard from the settings; the timer only runs once the user picks something.
    var standardSleepMode: SleepTimer.Mode { SleepTimer.mode(minutes: settings?.sleepTimerMinutes ?? 30) }

    /// nil switches it off.
    func setSleepTimer(_ mode: SleepTimer.Mode?) {
        sleepTimer = mode.map { SleepTimer($0) }
        player.volume = 1
        if mode != nil { EventLog.shared.add("Schlaf-Timer gestellt") }
    }

    /// True when the time is up and the playback was paused.
    private func tickSleepTimer(isPlaying: Bool) -> Bool {
        guard var timer = sleepTimer, timer.mode != .endOfEpisode else { return false }
        let isUp = timer.tick(isPlaying: isPlaying, uptime: ProcessInfo.processInfo.systemUptime)
        guard isUp else {
            sleepTimer = timer
            // The TV has its own volume, which stays as it is.
            if !cast.isActive, player.volume != timer.volume { player.volume = timer.volume }
            return false
        }
        pause()
        setSleepTimer(nil)
        saveProgress()
        return true
    }

    /// "Nach dieser Folge": no next episode.
    private func finishSleepTimerAtEpisodeEnd() -> Bool {
        guard sleepTimer?.mode == .endOfEpisode else { return false }
        setSleepTimer(nil)
        return true
    }

    // MARK: Casting

    func startCasting(to device: CastDiscovery.Device) {
        guard let stream = currentStream, !isShutdown else { return }
        let start = resumePosition()
        player.pause()
        if pip.isActive { pip.stop() }
        if Self.isPackage(stream) {
            // Load the episode online first; `attach` then starts the TV at the same position.
            saveProgress()
            pendingCastDevice = device
            beginLoad(startAt: start, language: currentLanguage, excluding: [])
            return
        }
        beginCast(to: device, stream: stream, start: start)
    }

    private func beginCast(to device: CastDiscovery.Device, stream: ResolvedStream, start: Double) {
        cast.begin(device: device, stream: stream, title: series.title, subtitle: castSubtitle,
                   imageURL: series.coverURL, startTime: start,
                   receiverAppID: settings?.castReceiverAppID ?? "")
        isPaused = false
    }

    func stopCasting() {
        cast.stop()
    }

    private var castSubtitle: String {
        episode.title.isEmpty ? episode.code : "\(episode.code) · \(episode.title)"
    }

    private func sendCurrentStreamToCast(start: Double) {
        guard let stream = currentStream else { return }
        cast.load(stream: stream, title: series.title, subtitle: castSubtitle, imageURL: series.coverURL,
                  startTime: start)
    }

    /// Receiver status (about once per second): drives the scrubber, stats and progress.
    private func castStatusChanged(_ status: CastClient.MediaStatus) {
        guard !isShutdown else { return }
        if !isScrubbing { position = cast.position }
        if duration <= 0, let d = cast.duration { duration = d }
        isPaused = cast.isPaused
        // Skip pill, recorder, progress saving and next-up hint run through the shared tick.
        tick(.zero, fromCast: true)
        updateNowPlaying()
    }

    private func castDidFinish() {
        guard !isShutdown else { return }
        if duration > 0 { position = duration }
        saveProgress(atEnd: true)
        recorder?.markEnded()
        if finishSleepTimerAtEpisodeEnd() { return }
        if settings?.autoplayNext == true && nextInfo != nil {
            playNext(finished: true)
        }
    }

    /// Casting stopped: continue locally (paused) where the TV was.
    private func castDidEnd(at last: Double) {
        guard !isShutdown else { return }
        saveProgress()
        isPaused = true
        if last > 0 { seek(to: last) }
        updateNowPlaying()
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        player.defaultRate = rate
        if player.timeControlStatus != .paused { player.rate = rate }
        updateNowPlaying()
    }

    func toggleVideoGravity() {
        videoGravity = videoGravity == .resizeAspect ? .resizeAspectFill : .resizeAspect
    }

    func attachLayer(_ layer: AVPlayerLayer) {
        pip.attach(to: layer)
        isPictureInPictureActive = pip.isActive
    }

    // MARK: Scrubbing

    func beginScrubbing() {
        guard !isScrubbing else { return }
        scrubWasPlaying = player.timeControlStatus != .paused
        isScrubbing = true
        // While casting only the TV jumps, once the finger is lifted.
        if !cast.isActive { player.pause() }
    }

    /// Updates the displayed position; real seeks are throttled with a tolerance.
    func scrub(to seconds: Double) {
        if !isScrubbing { beginScrubbing() }
        let target = clamped(seconds)
        position = target
        guard !cast.isActive else { return }
        let now = Date()
        guard now.timeIntervalSince(lastScrubSeek) >= 0.15 else { return }
        lastScrubSeek = now
        let tolerance = CMTime(seconds: 1, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: tolerance, toleranceAfter: tolerance)
    }

    func endScrubbing(at seconds: Double) {
        let target = clamped(seconds)
        position = target
        let resume = scrubWasPlaying
        scrubWasPlaying = false
        if cast.isActive {
            isScrubbing = false
            cast.seek(to: target)
            updateNowPlaying()
            return
        }
        resetProgressTracking()
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isScrubbing = false
                self.isPaused = self.player.timeControlStatus == .paused
                if resume { self.play() }
                self.updateNowPlaying()
            }
        }
    }

    private func resumePosition() -> Double {
        readyForSaving ? currentSeconds() : pendingStart
    }

    func switchLanguage(_ language: StreamLanguage) {
        guard language != currentLanguage else { return }
        saveProgress()
        library?.setPreferredLanguage(language, seriesSlug: series.slug)
        triedHosters = []
        autoFallbackUsed = false
        beginLoad(startAt: resumePosition(), language: language, excluding: [])
    }

    func switchHoster(_ name: String) {
        guard name != currentHoster else { return }
        saveProgress()
        let sameLanguage = hosters.filter { currentLanguage == nil || $0.language == currentLanguage }
        var others = Set(sameLanguage.map(\.name))
        others.remove(name)
        autoFallbackUsed = false
        beginLoad(startAt: resumePosition(), language: currentLanguage, excluding: others)
    }

    func retry() {
        // Links of the hosters expire: load the list again.
        hosters = []
        triedHosters = []
        autoFallbackUsed = false
        beginLoad(startAt: resumePosition(), language: currentLanguage, excluding: [])
    }

    func tryOtherHoster() {
        if let currentHoster { triedHosters.insert(currentHoster) }
        autoFallbackUsed = false
        beginLoad(startAt: resumePosition(), language: currentLanguage, excluding: triedHosters)
    }

    // MARK: Verification

    func openVerification() {
        guard !isShutdown else { return }
        let excluded = Set(lastExcludedHosters.map { $0.lowercased() })
        let hosterPriority = settings?.streamPreferences.hosterPriority ?? StreamPreferences.default.hosterPriority
        let preferredHoster = hosterPriority.first { !excluded.contains($0.lowercased()) }
        let preferredLang = lastRequestedLanguage ?? currentLanguage ?? library?.preferredLanguage(seriesSlug: series.slug)
        verificationRequest = VerificationRequest(
            episodeURL: AniworldClient.canonicalURL(for: episode),
            preferredHoster: preferredHoster,
            preferredLanguage: preferredLang
        )
    }

    func completeVerification(_ result: VerificationResult) {
        verificationRequest = nil
        isVerificationRequired = false
        guard let embedURL = result.embedURL, let hoster = result.hoster else {
            retry()
            return
        }
        let targetLang = result.language ?? lastRequestedLanguage ?? currentLanguage
        beginVerifiedLoad(embedURL: embedURL, hoster: hoster, language: targetLang, startAt: resumePosition())
    }

    func cancelVerification() {
        verificationRequest = nil
    }

    private func beginVerifiedLoad(embedURL: URL, hoster: String, language: StreamLanguage?, startAt: Double?) {
        guard !isShutdown else { return }
        loadTask?.cancel()
        countdownTask?.cancel()
        skipTimesTask?.cancel()
        countdown = nil
        generation += 1
        let gen = generation
        player.pause()
        readyForSaving = false
        isVerificationRequired = false
        state = .loading("Löse Stream auf…")
        loadTask = Task { [weak self] in
            await self?.runVerifiedLoad(gen: gen, embedURL: embedURL, hoster: hoster,
                                        language: language, startAt: startAt)
        }
    }

    private func runVerifiedLoad(gen: Int, embedURL: URL, hoster: String, language: StreamLanguage?,
                                 startAt: Double?) async {
        guard let service, let settings else { return }
        do {
            let stream = try await service.resolveVerifiedRedirect(
                embedURL, hoster: hoster, language: language, verify: settings.verifyStreams)
            guard gen == generation else { return }
            loadSkipTimes(service: service, gen: gen)
            let start = startAt ?? savedStartPosition()
            attach(stream: stream, language: stream.language ?? language, start: start, gen: gen)
        } catch {
            guard gen == generation, !Task.isCancelled, !(error is CancellationError) else { return }
            // Direct embed failed or wasn't a supported extractor: fall back to full resolution with synced cookies.
            await runLoad(gen: gen, startAt: startAt, language: language, excluding: [])
        }
    }

    // MARK: Errors

    private static func message(for error: Error) -> String {
        if let a = error as? AniworldError {
            switch a {
            case .cloudflareChallenge:
                return "aniworld.to verlangt gerade eine Browser-Prüfung (Cloudflare). Bitte später erneut versuchen."
            case .http(let status, _):
                return "Der Server hat mit einem Fehler geantwortet (HTTP \(status))."
            case .parsing:
                return "Die Seite konnte nicht gelesen werden. Eventuell hat sich aniworld.to geändert."
            case .noPlayableStream:
                return "Kein abspielbarer Stream gefunden. Alle Hoster sind gerade nicht erreichbar."
            case .cancelled:
                return "Abgebrochen."
            }
        }
        if error is URLError {
            return "Keine Verbindung zum Server. Bitte Internetverbindung prüfen."
        }
        return "Unbekannter Fehler: \(error.localizedDescription)"
    }
}
