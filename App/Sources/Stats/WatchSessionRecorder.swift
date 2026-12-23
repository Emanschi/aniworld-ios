import Foundation
import AniworldKit

/// Turns the player's ticks into `WatchSession`s.
///
/// - The watch time counts real (wall-clock) seconds in which the video was really playing;
///   seeks and scrubbing do not add time.
/// - A session opens on the first tick of actual playback and ends on episode switch, player close,
///   app background, a hoster/language reload, or after a pause of more than 10 minutes.
/// - Sessions under 30 seconds are dropped by the store.
/// - An episode only counts as completed when most of it was really played (`EpisodeWatchProgress`);
///   jumping to the end is not enough.
@MainActor
final class WatchSessionRecorder {
    /// Everything that describes the episode being played.
    struct Context {
        var series: SeriesSummary
        var episode: EpisodeRef
        var language: StreamLanguage?
        var hoster: String
        var offline: Bool
    }

    private struct Open {
        var id = UUID().uuidString
        var startedAt: Date
        var lastPlayingAt: Date
        var watchedSeconds: Double = 0
        var rateSeconds: Double = 0
        var skippedSeconds: Double = 0
        /// Watch time at the last checkpoint written to disk.
        var checkpointedSeconds: Double = 0
        var bytesWiFi: Int64 = 0
        var bytesCellular: Int64 = 0
    }

    static let maxPauseSeconds: TimeInterval = 10 * 60
    private static let maxTickGap: TimeInterval = 2.0
    /// The running session is saved this often (watch time), so a crash or kill loses at most this much.
    private static let checkpointSeconds: Double = 60

    private let store: WatchStatsStore
    private var context: Context?
    private var open: Open?
    private var lastTickAt: Date?
    private var duration: Double = 0
    /// What was played of the current episode (survives session splits).
    private var progress = EpisodeWatchProgress()
    /// The completion of the current episode was already stored (once per episode).
    private var completionStored = false
    /// Bytes loaded while no session was open yet (start-up buffering) or after one was closed; they
    /// belong to the next session. Nil until something was measured.
    private var pendingWiFi: Int64 = 0
    private var pendingCellular: Int64 = 0
    /// Called when watching this episode turned today into a streak day; passes the new streak length.
    var onStreakExtended: ((Int) -> Void)?

    init(store: WatchStatsStore) {
        self.store = store
    }

    /// A new item was attached. Ends any running session first.
    func prepare(_ context: Context) {
        let sameEpisode = self.context?.episode.id == context.episode.id
        finish()
        if !sameEpisode {
            progress = EpisodeWatchProgress(earlierSeconds: EpisodeWatchProgress.earlierSeconds(
                in: store.sessions, slug: context.series.slug, season: context.episode.season,
                episode: context.episode.number))
            completionStored = false
        }
        self.context = context
        lastTickAt = nil
        duration = 0
    }

    /// Playback of the episode is over (leaving it): ends the session and forgets the episode.
    func clear() {
        finish()
        context = nil
        pendingWiFi = 0
        pendingCellular = 0
        progress = EpisodeWatchProgress()
        completionStored = false
    }

    func updateContext(language: StreamLanguage?, hoster: String?) {
        guard var c = context else { return }
        if let language { c.language = language }
        if let hoster { c.hoster = hoster }
        context = c
    }

    /// Called on every periodic time-observer tick. `remote`: the TV plays; its status arrives less often and
    /// not at all while iOS suspends the app, so longer gaps are fine if the position moved with the clock.
    func tick(now: Date = Date(), position: Double, duration: Double, isPlaying: Bool, rate: Double,
              remote: Bool = false) {
        guard context != nil else { return }
        if duration > 0 { self.duration = duration }
        let delta: Double = lastTickAt.map { now.timeIntervalSince($0) } ?? 0
        progress.tick(position: position, duration: duration,
                      elapsed: remote || delta <= Self.maxTickGap ? delta : 0, rate: rate,
                      isPlaying: isPlaying, tolerance: remote ? 3 : 1)
        lastTickAt = now
        guard isPlaying else { return }

        if let o = open, now.timeIntervalSince(o.lastPlayingAt) > Self.maxPauseSeconds {
            // Long pause: close at the last moment of real playback, continue in a new session.
            finish(endedAt: o.lastPlayingAt)
        }
        if open == nil {
            var fresh = Open(startedAt: now, lastPlayingAt: now)
            fresh.bytesWiFi = pendingWiFi
            fresh.bytesCellular = pendingCellular
            pendingWiFi = 0
            pendingCellular = 0
            open = fresh
        }
        // Gaps (pause, buffering, backgrounding) are not watch time.
        if delta > 0, delta <= Self.maxTickGap, var o = open {
            o.watchedSeconds += delta
            o.rateSeconds += delta * max(rate, 0)
            o.lastPlayingAt = now
            open = o
        } else if var o = open {
            o.lastPlayingAt = now
            open = o
        }
        storeCompletionIfNeeded()
        checkpointIfNeeded()
    }

    /// Saves the still running session (same id, replaced on every save) without closing it.
    private func checkpointIfNeeded() {
        guard var o = open, o.watchedSeconds - o.checkpointedSeconds >= Self.checkpointSeconds,
              let session = makeSession(o, endedAt: o.lastPlayingAt) else { return }
        o.checkpointedSeconds = o.watchedSeconds
        open = o
        store.record(session, notifySync: false)
    }

    /// As soon as the episode counts as completed, the running session is stored right away (and
    /// continues in a new one), so the streak updates during the episode and not only when leaving it.
    private func storeCompletionIfNeeded() {
        guard !completionStored, progress.isCompleted,
              let o = open, o.watchedSeconds >= 30 else { return }
        completionStored = true
        let wasDone = store.streak().todayDone
        finish()
        let after = store.streak()
        if !wasDone && after.todayDone { onStreakExtended?(after.current) }
    }

    /// Network bytes loaded for the playing item since the last call (streams only), split by network type.
    func addBytes(_ bytes: Int64, cellular: Bool) {
        guard bytes > 0, context != nil else { return }
        if var o = open {
            if cellular { o.bytesCellular += bytes } else { o.bytesWiFi += bytes }
            open = o
        } else if cellular {
            pendingCellular += bytes
        } else {
            pendingWiFi += bytes
        }
    }

    /// Media seconds skipped by an intro / outro / recap skip.
    func noteSkipped(seconds: Double) {
        guard seconds > 0, seconds < 3600 else { return }
        progress.noteSkipped(seconds: seconds)
        guard var o = open else { return }
        o.skippedSeconds += seconds
        open = o
    }

    /// The item played to its end.
    func markEnded() {
        progress.markEnded()
        storeCompletionIfNeeded()
    }

    /// Ends the running session (if any) and stores it.
    func finish(endedAt: Date? = nil) {
        defer {
            open = nil
            lastTickAt = nil
        }
        guard let o = open, let session = makeSession(o, endedAt: endedAt ?? o.lastPlayingAt) else { return }
        store.record(session)
    }

    private func makeSession(_ o: Open, endedAt end: Date) -> WatchSession? {
        guard let c = context, o.watchedSeconds >= 30 else { return nil }
        let avgRate: Double = o.watchedSeconds > 0 ? o.rateSeconds / o.watchedSeconds : 1
        let session = WatchSession(
            id: o.id,
            seriesSlug: c.series.slug,
            seriesTitle: c.series.title,
            coverURL: c.series.coverURL,
            season: c.episode.season,
            episode: c.episode.number,
            language: c.language,
            hoster: c.hoster,
            startedAt: o.startedAt,
            endedAt: max(end, o.startedAt),
            watchedSeconds: o.watchedSeconds,
            playbackRate: avgRate,
            episodeDuration: duration,
            completed: progress.isCompleted,
            skippedSeconds: o.skippedSeconds,
            wasOffline: c.offline,
            deviceID: store.deviceID,
            bytesWiFi: c.offline ? nil : o.bytesWiFi,
            bytesCellular: c.offline ? nil : o.bytesCellular
        )
        return session
    }
}
