import Foundation

/// Parses the `GET /api/search/suggest?term=...` JSON object (`{shows: [{name, url, poster, year}]}`)
/// as well as the legacy array payload for backwards compatibility in tests/fixtures.
enum SearchParser {
    static func parse(_ data: Data, query: String = "", baseURL: URL = AniworldClient.defaultBaseURL) -> [SeriesSummary] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        if let dict = json as? [String: Any], let shows = dict["shows"] as? [[String: Any]] {
            return parseShows(shows, query: query, baseURL: baseURL)
        }
        if let array = json as? [Any] {
            return parse(array.compactMap { $0 as? [String: Any] }, query: query, baseURL: baseURL)
        }
        return []
    }

    static func parseShows(_ shows: [[String: Any]], query: String = "",
                           baseURL: URL = AniworldClient.defaultBaseURL) -> [SeriesSummary] {
        var seen = Set<String>()
        var out: [SeriesSummary] = []
        for entry in shows {
            guard let link = entry["url"] as? String, let slug = seriesSlug(link),
                  seen.insert(slug).inserted,
                  let url = Support.absoluteURL("/anime/\(slug)", base: baseURL) else { continue }
            let title = Support.cleanHTMLText(entry["name"] as? String ?? "")
            let year = (entry["year"] as? Int).map(String.init) ?? ""
            let poster = (entry["poster"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let cover = poster.isEmpty ? nil : Support.jpgMediaURL("/media/images/channel/desktop/\(poster)", base: baseURL)
            out.append(SeriesSummary(slug: slug, title: title.isEmpty ? slug : title, url: url,
                                     description: year, coverURL: cover))
        }
        return prioritizeMatches(out, query: query)
    }

    /// The site ranks loosely, so series whose title contains `query` move to the front (stable).
    static func parse(_ payload: [[String: Any]], query: String = "",
                      baseURL: URL = AniworldClient.defaultBaseURL) -> [SeriesSummary] {
        var seen = Set<String>()
        var out: [SeriesSummary] = []
        for entry in payload {
            let rawLink = (entry["url"] as? String) ?? (entry["link"] as? String)
            guard let link = rawLink, let slug = seriesSlug(link),
                  seen.insert(slug).inserted,
                  let url = Support.absoluteURL("/anime/\(slug)", base: baseURL) else { continue }
            let title = Support.cleanHTMLText((entry["name"] as? String) ?? (entry["title"] as? String) ?? "")
            let desc = Support.cleanHTMLText(entry["description"] as? String ?? "")
            out.append(SeriesSummary(slug: slug, title: title, url: url, description: desc))
        }
        return prioritizeMatches(out, query: query)
    }

    private static func prioritizeMatches(_ items: [SeriesSummary], query: String) -> [SeriesSummary] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return items }
        return items.filter { $0.title.lowercased().contains(needle) }
            + items.filter { !$0.title.lowercased().contains(needle) }
    }

    /// The slug when `link` is a series root (`/anime/<slug>` or legacy `/anime/stream/<slug>`).
    static func seriesSlug(_ link: String) -> String? {
        Support.seriesSlug(link)
    }
}
