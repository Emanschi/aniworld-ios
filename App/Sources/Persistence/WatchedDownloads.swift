import Foundation
import AniworldKit

/// Which downloads are still useful, depending on what was watched (on any device). Pure logic, tested on Linux.
enum WatchedDownloads {
    /// A download or a waiting job with the time it was made.
    struct Item: Sendable {
        var id: String
        var createdAt: Date
    }

    /// Downloads that "Gesehene Folgen automatisch löschen" may remove: watched after they were loaded.
    /// An episode loaded again after watching it (to see it once more) stays, and so does the playing one.
    static func removable(_ items: [Item], progress: [String: EpisodeProgress], playing: String?) -> [String] {
        items.filter { item in
            guard item.id != playing, let p = progress[item.id], p.watched else { return false }
            return p.updatedAt > item.createdAt
        }.map { $0.id }
    }

    /// Episodes a "load the season" button should fetch: released and not watched yet.
    static func worthLoading(_ episodes: [EpisodeRef], progress: [String: EpisodeProgress]) -> [EpisodeRef] {
        episodes.filter { !$0.isUpcoming && progress[$0.id]?.watched != true }
    }

    /// Every released episode, watched or not ("Alle Folgen laden").
    static func released(_ episodes: [EpisodeRef]) -> [EpisodeRef] { episodes.filter { !$0.isUpcoming } }

    /// Downloads the user may delete by hand as "gesehen": watched at any time, also before they were loaded.
    static func watched(_ ids: [String], progress: [String: EpisodeProgress]) -> [String] {
        ids.filter { progress[$0]?.watched == true }
    }

    /// Where automatic refilling starts: `episode` itself if it is still to be watched, else the one after it.
    struct RefillStart: Sendable {
        var season: Int
        var number: Int
    }

    /// The next `count` episodes to keep ready: released, not watched, from `start` on. `episodes` are the
    /// seasons in order. `skipped` are episodes the user removed by hand; they stay away and don't count.
    static func refillTargets(_ episodes: [EpisodeRef], from start: RefillStart, count: Int,
                              progress: [String: EpisodeProgress], skipped: Set<String>) -> [EpisodeRef] {
        let sorted = episodes.filter { $0.season > 0 }.sorted { ($0.season, $0.number) < ($1.season, $1.number) }
        let open = sorted.filter {
            ($0.season, $0.number) >= (start.season, start.number)
                && !$0.isUpcoming && progress[$0.id]?.watched != true && !skipped.contains($0.id)
        }
        return Array(open.prefix(max(count, 0)))
    }

    /// Series slug of an episode id ("<slug>-s<season>e<number>").
    static func slug(ofEpisode id: String) -> String? {
        guard let cut = id.range(of: "-s", options: .backwards) else { return nil }
        let slug = String(id[..<cut.lowerBound])
        return slug.isEmpty ? nil : slug
    }

    /// Next episode when only the downloads are known (no connection): the directly following one, never one
    /// after a gap, because the missing episode would be skipped unnoticed.
    static func next(after current: EpisodeRef, downloaded: [EpisodeRef]) -> EpisodeRef? {
        if let next = downloaded.first(where: { $0.season == current.season && $0.number == current.number + 1 }) {
            return next
        }
        guard current.season > 0,
              !downloaded.contains(where: { $0.season == current.season && $0.number > current.number }) else {
            return nil
        }
        return downloaded.first { $0.season == current.season + 1 && $0.number == 1 }
    }
}
