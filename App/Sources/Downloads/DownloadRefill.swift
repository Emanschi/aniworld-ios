import Foundation
import Observation
import AniworldKit

/// "Automatisch nachladen": keeps the next few unwatched episodes of chosen series downloaded. A watched one is
/// deleted and the next one is loaded over Wi-Fi. State is local, never synced.
@MainActor
@Observable
final class DownloadRefill {
    private struct Entry: Codable {
        var series: SeriesSummary
        /// Where the user switched it on; used until something of the series is watched after that.
        var season: Int
        var number: Int
        var since: Date
    }

    private struct State: Codable {
        var series: [String: Entry] = [:]
        /// Unwatched episodes the user deleted or cancelled: not loaded again on their own.
        var skipped: Set<String> = []
    }

    private var state = State()
    @ObservationIgnored weak var manager: DownloadManager?
    @ObservationIgnored private let service: AniworldService
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let library: LibraryStore?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var running: Set<String> = []
    @ObservationIgnored private var again: Set<String> = []
    @ObservationIgnored private var lastFullRun = Date.distantPast
    private static let key = "downloads.refill"

    init(service: AniworldService, settings: SettingsStore, library: LibraryStore?,
         defaults: UserDefaults = .standard) {
        self.service = service
        self.settings = settings
        self.library = library
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let stored = try? JSONDecoder().decode(State.self, from: data) {
            state = stored
        }
    }

    // MARK: State

    func isActive(_ slug: String) -> Bool { settings.refillMode != .off && state.series[slug] != nil }

    /// Series with refilling switched on, for the settings.
    var activeSeries: [SeriesSummary] {
        state.series.values.map(\.series)
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    /// `start`: first episode to keep ready.
    func activate(_ series: SeriesSummary, from start: EpisodeRef) {
        state.series[series.slug] = Entry(series: series, season: start.season, number: start.number, since: Date())
        save()
        refill(series.slug)
    }

    func deactivate(_ slug: String) {
        guard state.series[slug] != nil else { return }
        state.series[slug] = nil
        state.skipped = state.skipped.filter { WatchedDownloads.slug(ofEpisode: $0) != slug }
        save()
    }

    func deactivateAll() {
        state = State()
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: Self.key) }
    }

    // MARK: Events from the download manager

    /// The user started downloads. In mode "Immer" that also switches refilling on.
    func userStarted(_ series: SeriesSummary, episodes: [EpisodeRef]) {
        let ids = Set(episodes.map(\.id))
        if !state.skipped.isDisjoint(with: ids) {
            state.skipped.subtract(ids)
            save()
        }
        guard settings.refillMode == .always, state.series[series.slug] == nil,
              let first = episodes.filter({ $0.season > 0 }).min(by: { ($0.season, $0.number) < ($1.season, $1.number) })
        else { return }
        activate(series, from: first)
    }

    /// A download was removed. Unwatched means on purpose, so it must not come back by itself.
    func removed(_ id: String) {
        guard let slug = WatchedDownloads.slug(ofEpisode: id), state.series[slug] != nil,
              library?.progressByEpisode[id]?.watched != true, !state.skipped.contains(id) else { return }
        state.skipped.insert(id)
        save()
    }

    // MARK: Refilling

    /// All chosen series, e.g. to pick up newly released episodes. At most every 30 minutes.
    func refillAllIfDue() {
        guard settings.refillMode != .off, Date().timeIntervalSince(lastFullRun) > 30 * 60 else { return }
        lastFullRun = Date()
        for slug in state.series.keys { refill(slug) }
    }

    func refill(_ slug: String) {
        guard isActive(slug) else { return }
        guard running.insert(slug).inserted else {
            again.insert(slug)
            return
        }
        Task { [weak self] in
            await self?.run(slug)
            guard let self else { return }
            self.running.remove(slug)
            if self.again.remove(slug) != nil { self.refill(slug) }
        }
    }

    private func run(_ slug: String) async {
        guard let entry = state.series[slug] else { return }
        manager?.removeWatched(seriesSlug: slug)

        var start = WatchedDownloads.RefillStart(season: entry.season, number: entry.number)
        if let last = library?.lastWatched(seriesSlug: slug), last.updatedAt > entry.since, last.episode.season > 0 {
            start = .init(season: last.episode.season, number: last.episode.number)
        }
        let count = settings.refillCount
        func targets(_ episodes: [EpisodeRef]) -> [EpisodeRef] {
            WatchedDownloads.refillTargets(episodes, from: start, count: count,
                                           progress: library?.progressByEpisode ?? [:], skipped: state.skipped)
        }

        // Without a connection nothing happens; the next event or app start tries again.
        guard var episodes = try? await service.episodes(slug: slug, season: start.season) else { return }
        if targets(episodes).count < count, let detail = try? await service.seriesDetail(slug: slug) {
            for season in detail.seasons.map(\.number).filter({ $0 > start.season }).sorted() {
                guard let more = try? await service.episodes(slug: slug, season: season) else { break }
                episodes += more
                if targets(episodes).count >= count { break }
            }
        }
        // Switched off, or everything deleted, while the pages were loading.
        guard isActive(slug), let manager else { return }
        // Failed ones are left to the user, otherwise they would be tried forever.
        let missing = targets(episodes).filter { manager.state(for: $0.id) == .none }
        guard !missing.isEmpty else { return }
        manager.download(series: entry.series, episodes: missing,
                         language: library?.preferredLanguage(seriesSlug: slug) ?? settings.languagePriority.first,
                         onlyOnWiFi: true, automatic: true)
    }
}
