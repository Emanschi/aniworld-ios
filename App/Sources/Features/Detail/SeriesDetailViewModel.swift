import Foundation
import Observation
import AniworldKit

@MainActor
@Observable
final class SeriesDetailViewModel {
    var detail: SeriesDetail?
    var detailPhase: LoadPhase = .loading
    var selectedSeason: Int?
    var episodesBySeason: [Int: [EpisodeRef]] = [:]
    var episodesPhase: LoadPhase = .loading
    /// True while the page shows only the downloaded episodes because aniworld.to is not reachable.
    private(set) var isOffline = false

    private var hasLoadedDetail = false
    private var loadedAt = Date.distantPast

    var seasons: [SeasonRef] { detail?.seasons ?? [] }

    var currentEpisodes: [EpisodeRef] {
        guard let selectedSeason else { return [] }
        return episodesBySeason[selectedSeason] ?? []
    }

    /// First regular episode (S01E01 or the first available), for the "Abspielen" button.
    var firstEpisode: EpisodeRef? {
        let regular = episodesBySeason.keys.filter { $0 > 0 }.sorted()
        if let season = regular.first, let episode = episodesBySeason[season]?.first {
            return episode
        }
        if let films = episodesBySeason[0]?.first, seasons.allSatisfy({ $0.isFilms }) {
            return films
        }
        return nil
    }

    /// Summary enriched with whatever the detail page provided.
    func summary(fallback: SeriesSummary) -> SeriesSummary {
        guard let detail else { return fallback }
        var summary = detail.summary
        if summary.coverURL == nil { summary.coverURL = detail.coverURL ?? fallback.coverURL }
        if summary.description.isEmpty { summary.description = detail.description }
        return summary
    }

    /// - Parameter downloaded: downloaded episodes of this series; shown instead of an error when
    ///   the page cannot be loaded (no connection), so downloads stay playable from the series page.
    func load(series: SeriesSummary, preferredSeason: Int?, service: AniworldService,
              downloaded: [EpisodeRef] = []) async {
        if hasLoadedDetail { return }
        if !isOffline {
            detailPhase = .loading
            episodesPhase = .loading
        }
        do {
            EventLog.shared.add("Serienseite geöffnet")
            let loaded = try await service.seriesDetail(slug: series.slug)
            if Task.isCancelled { return }
            if isOffline {
                // Back online: drop the offline lists so all episodes load again.
                isOffline = false
                episodesBySeason = [:]
            }
            detail = loaded
            detailPhase = .loaded
            hasLoadedDetail = true
            loadedAt = Date()
            let numbers = loaded.seasons.map { $0.number }
            var target: Int?
            if let preferredSeason, numbers.contains(preferredSeason) {
                target = preferredSeason
            } else {
                target = numbers.first(where: { $0 > 0 }) ?? numbers.first
            }
            if let target {
                await selectSeason(target, slug: series.slug, service: service)
            } else {
                episodesPhase = .loaded
            }
        } catch {
            if Task.isCancelled { return }
            EventLog.shared.add("Serienseite fehlgeschlagen", error: error)
            if !downloaded.isEmpty {
                showOffline(series: series, downloaded: downloaded, preferredSeason: preferredSeason)
            } else if !isOffline {
                detailPhase = .failed(error)
            }
        }
    }

    /// Builds seasons and episode lists from the downloads alone.
    private func showOffline(series: SeriesSummary, downloaded: [EpisodeRef], preferredSeason: Int?) {
        var bySeason: [Int: [EpisodeRef]] = [:]
        for episode in downloaded {
            guard !(bySeason[episode.season]?.contains(where: { $0.id == episode.id }) ?? false) else { continue }
            bySeason[episode.season, default: []].append(episode)
        }
        for key in bySeason.keys {
            bySeason[key]?.sort { $0.number < $1.number }
        }
        // Regular seasons first, films (0) last – like the online page.
        let numbers = bySeason.keys.sorted { a, b in
            if a == 0 { return false }
            if b == 0 { return true }
            return a < b
        }
        detail = SeriesDetail(summary: series, description: series.description, coverURL: series.coverURL,
                              seasons: numbers.map { SeasonRef(number: $0) })
        episodesBySeason = bySeason
        isOffline = true
        if let preferredSeason, numbers.contains(preferredSeason) {
            selectedSeason = preferredSeason
        } else if let current = selectedSeason, numbers.contains(current) {
            selectedSeason = current
        } else {
            selectedSeason = numbers.first
        }
        detailPhase = .loaded
        episodesPhase = .loaded
    }

    /// Episodes of all regular seasons (films excluded), loading seasons that weren't opened yet.
    func allRegularEpisodes(slug: String, service: AniworldService) async throws -> [EpisodeRef] {
        var out: [EpisodeRef] = []
        for season in seasons where !season.isFilms {
            if episodesBySeason[season.number] == nil {
                episodesBySeason[season.number] = try await service.episodes(slug: slug, season: season.number)
            }
            out += episodesBySeason[season.number] ?? []
        }
        return out
    }

    func selectSeason(_ number: Int, slug: String, service: AniworldService) async {
        selectedSeason = number
        if episodesBySeason[number] != nil {
            episodesPhase = .loaded
            return
        }
        episodesPhase = .loading
        do {
            let episodes = try await service.episodes(slug: slug, season: number)
            episodesBySeason[number] = episodes
            if selectedSeason == number { episodesPhase = .loaded }
        } catch {
            if Task.isCancelled { return }
            EventLog.shared.add("Folgenliste fehlgeschlagen", error: error)
            if selectedSeason == number { episodesPhase = .failed(error) }
        }
    }

    /// Fetches page and visible season again; what is on screen stays until the new data is there.
    func refresh(series: SeriesSummary, service: AniworldService, downloaded: [EpisodeRef] = []) async {
        guard hasLoadedDetail, let season = selectedSeason else {
            await load(series: series, preferredSeason: selectedSeason, service: service, downloaded: downloaded)
            return
        }
        guard let fresh = try? await service.seriesDetail(slug: series.slug),
              let episodes = try? await service.episodes(slug: series.slug, season: season) else { return }
        detail = fresh
        // Other seasons load again when they are opened.
        let current = selectedSeason
        episodesBySeason = [season: episodes]
        loadedAt = Date()
        if let current, current != season { await selectSeason(current, slug: series.slug, service: service) }
        else { episodesPhase = .loaded }
    }

    func refreshIfStale(series: SeriesSummary, service: AniworldService) async {
        guard hasLoadedDetail, Date().timeIntervalSince(loadedAt) > 30 * 60 else { return }
        await refresh(series: series, service: service)
    }

    func reload(series: SeriesSummary, preferredSeason: Int?, service: AniworldService,
                downloaded: [EpisodeRef] = []) async {
        if hasLoadedDetail, let selectedSeason {
            await selectSeason(selectedSeason, slug: series.slug, service: service)
        } else {
            await load(series: series, preferredSeason: preferredSeason, service: service, downloaded: downloaded)
        }
    }
}
