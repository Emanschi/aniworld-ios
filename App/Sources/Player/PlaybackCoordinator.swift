import Foundation
import Observation
import AniworldKit

/// One playback session presented full screen. Owned by Agent C.
struct PlaybackSession: Identifiable, Hashable {
    let id = UUID()
    var series: SeriesSummary
    var episode: EpisodeRef
    /// Episodes of the current season, for next/previous. May be empty — the
    /// player then loads them itself.
    var seasonEpisodes: [EpisodeRef]
    var language: StreamLanguage?
    /// Start position in seconds (nil = resume from saved progress / start).
    var startAt: Double?
}

/// Why nothing follows after the last watched episode of a series.
enum CaughtUp: String {
    case finished, waiting, film

    /// Replaces "Nächste Folge".
    var label: String {
        switch self {
        case .finished: "Alles gesehen"
        case .waiting: "Wartet auf neue Folge"
        case .film: "Film gesehen"
        }
    }

    func message(title: String) -> String {
        switch self {
        case .finished: "Nach dieser Folge kommt bei „\(title)“ keine weitere. Zum erneuten Schauen tippe auf der Serienseite auf eine Folge."
        case .waiting: "Die nächste Folge von „\(title)“ ist noch nicht erschienen."
        case .film: "Das war der letzte Film von „\(title)“. Folgen findest du auf der Serienseite."
        }
    }
}

/// Entry point the UI uses to start playback. RootView presents
/// `PlayerScreen(session:)` whenever `activeSession` is non-nil.
@MainActor
@Observable
final class PlaybackCoordinator {
    var activeSession: PlaybackSession?
    /// True while Picture in Picture is active: the full-screen player stays mounted (keeping the
    /// AVPlayer alive) but is hidden so the user can browse the app.
    var isMinimized = false

    /// Message for the user, shown as an alert.
    var notice: String?
    /// Downloaded episodes of a series, to find the next one without a connection.
    @ObservationIgnored var downloadedEpisodes: ((String) -> [EpisodeRef])?
    /// The last `nextEpisode` lookup failed because a page could not be loaded.
    @ObservationIgnored private var lookupFailed = false

    /// Series without a next episode: slug -> "<episode id>|<reason>". Only valid for that episode.
    private var caughtUpBySlug: [String: String] =
        UserDefaults.standard.dictionary(forKey: "playback.caughtUp") as? [String: String] ?? [:]

    /// Set when the last lookup found nothing after the entry's episode.
    func caughtUp(_ entry: WatchEntry) -> CaughtUp? {
        guard entry.isFinished, let parts = caughtUpBySlug[entry.series.slug]?.split(separator: "|"),
              parts.count == 2, parts[0] == entry.episode.id else { return nil }
        return CaughtUp(rawValue: String(parts[1]))
    }

    private func remember(_ reason: CaughtUp?, after episode: EpisodeRef, slug: String) {
        let value = reason.map { "\(episode.id)|\($0.rawValue)" }
        guard caughtUpBySlug[slug] != value else { return }
        caughtUpBySlug[slug] = value
        UserDefaults.standard.set(caughtUpBySlug, forKey: "playback.caughtUp")
    }

    @ObservationIgnored let service: AniworldService
    @ObservationIgnored let library: LibraryStore
    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored private var resumeTask: Task<Void, Never>?

    init(service: AniworldService, library: LibraryStore, settings: SettingsStore) {
        self.service = service
        self.library = library
        self.settings = settings
    }

    /// Plays `episode`. `language` nil → series' preferred language, then settings priority.
    func play(series: SeriesSummary, episode: EpisodeRef, seasonEpisodes: [EpisodeRef] = [],
              language: StreamLanguage? = nil, fromStart: Bool = false) {
        isMinimized = false
        activeSession = PlaybackSession(
            series: series, episode: episode, seasonEpisodes: seasonEpisodes,
            language: language ?? library.preferredLanguage(seriesSlug: series.slug),
            startAt: fromStart ? 0 : nil
        )
    }

    /// Resumes a "Weiterschauen" entry; if it was finished, plays the next episode.
    func resume(_ entry: WatchEntry) {
        resumeTask?.cancel()
        guard entry.isFinished else {
            play(series: entry.series, episode: entry.episode, language: entry.language)
            return
        }
        resumeTask = Task { [weak self] in
            guard let self else { return }
            let next = await self.nextEpisode(after: entry.episode, in: entry.series, seasonEpisodes: [])
            if Task.isCancelled { return }
            if case let (episode, episodes)? = next {
                self.play(series: entry.series, episode: episode, seasonEpisodes: episodes,
                          language: entry.language, fromStart: true)
            } else if self.lookupFailed {
                // Not "no next episode", just unknown: starting the old one over would be wrong.
                self.notice = "Die nächste Folge konnte nicht geladen werden. Prüfe deine Internetverbindung und versuche es erneut."
            } else {
                // Nothing follows: say so instead of starting the last episode over.
                self.notice = (self.caughtUp(entry) ?? .finished).message(title: entry.series.title)
            }
        }
    }

    /// Next episode after `after`: same season first, then the first episode of the next
    /// season (films and season 0 are skipped unless `after` is a film). Returns the episode
    /// together with the episode list of its season. nil if there is none or on network errors.
    func nextEpisode(after: EpisodeRef, in series: SeriesSummary,
                     seasonEpisodes: [EpisodeRef]) async -> (EpisodeRef, [EpisodeRef])? {
        lookupFailed = false
        var current = seasonEpisodes.filter { $0.season == after.season }
        if current.isEmpty || !current.contains(where: { $0.id == after.id }) {
            guard let fetched = try? await service.episodes(slug: series.slug, season: after.season) else {
                return nextDownloaded(after: after, slug: series.slug)
            }
            current = fetched
        }
        let sorted = current.sorted { $0.number < $1.number }
        // Announced ("Demnächst") episodes cannot be played yet: never autoplay into them.
        if let next = sorted.first(where: { $0.number > after.number && !$0.isUpcoming }) {
            remember(nil, after: after, slug: series.slug)
            return (next, sorted)
        }
        // The rest of this season is not released yet, so later seasons are not next either.
        if sorted.contains(where: { $0.number > after.number && $0.isUpcoming }) {
            remember(.waiting, after: after, slug: series.slug)
            return nil
        }
        // Films have no "next season".
        if after.season == 0 {
            remember(.film, after: after, slug: series.slug)
            return nil
        }

        guard let detail = try? await service.seriesDetail(slug: series.slug) else {
            return nextDownloaded(after: after, slug: series.slug)
        }
        let later = detail.seasons.map(\.number).filter { $0 > after.season }.sorted()
        var announced = false
        for number in later {
            if Task.isCancelled { return nil }
            guard let eps = try? await service.episodes(slug: series.slug, season: number) else {
                // Skipping an unknown season could jump over it.
                lookupFailed = true
                return nil
            }
            let ordered = eps.sorted { $0.number < $1.number }
            if let first = ordered.first(where: { !$0.isUpcoming }) {
                remember(nil, after: after, slug: series.slug)
                return (first, ordered)
            }
            if !ordered.isEmpty { announced = true }
        }
        remember(announced ? .waiting : .finished, after: after, slug: series.slug)
        return nil
    }

    /// Without a connection: the directly following episode, if it is downloaded.
    private func nextDownloaded(after: EpisodeRef, slug: String) -> (EpisodeRef, [EpisodeRef])? {
        let stored = downloadedEpisodes?(slug) ?? []
        guard let next = WatchedDownloads.next(after: after, downloaded: stored) else {
            lookupFailed = true
            return nil
        }
        return (next, stored.filter { $0.season == next.season }.sorted { $0.number < $1.number })
    }

    func dismiss() {
        isMinimized = false
        activeSession = nil
    }
}
