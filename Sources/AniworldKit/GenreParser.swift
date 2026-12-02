import Foundation
import SwiftSoup

/// Genre index (links `/genre/<slug>` on `/suche` or `/`), genre listing pages
/// (`/genre/<slug>[?page=<page>]`) and the full series list (`/animes`).
enum GenreParser {
    /// Audio/subtitle availability that the site lists as pseudo-genres.
    static let languageSlugs: Set<String> = ["ger", "gersub", "gerdub", "eng", "engsub", "engdub"]

    /// A genre for an `href` of the form `/genre/<slug>` (absolute or relative); nil for language
    /// pseudo-genres, pagination links (`/genre/<slug>/2` or `?page=...`) and anything else.
    static func genreRef(href: String, name: String) -> GenreRef? {
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("?page=") || trimmed.contains("&page=") { return nil }
        let path = Support.path(of: trimmed)
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count == 2, parts[0] == "genre" else { return nil }
        let slug = parts[1]
        guard !slug.isEmpty, !languageSlugs.contains(slug.lowercased()) else { return nil }
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return GenreRef(slug: slug, name: cleaned.isEmpty ? slug : cleaned)
    }

    /// All distinct genres linked on the page, in page order, without language pseudo-genres.
    static func parseGenres(_ html: String) -> [GenreRef] {
        guard let doc = try? SwiftSoup.parse(html), let anchors = try? doc.select("a[href]") else { return [] }
        var seen = Set<String>()
        var out: [GenreRef] = []
        for a in anchors.array() {
            guard let href = try? a.attr("href"),
                  let ref = genreRef(href: href, name: (try? a.text()) ?? ""),
                  seen.insert(ref.slug).inserted else { continue }
            out.append(ref)
        }
        return out
    }

    /// Highest page number linked from the pagination of a genre page (1 when there is none).
    static func lastPage(_ html: String, slug: String) -> Int {
        guard let doc = try? SwiftSoup.parse(html), let anchors = try? doc.select("a[href]") else { return 1 }
        var last = 1
        for a in anchors.array() {
            guard let href = try? a.attr("href") else { continue }
            let path = Support.path(of: href)
            let parts = path.split(separator: "/").map(String.init)
            if parts.count == 2, parts[0] == "genre", parts[1] == slug,
               let comps = URLComponents(string: href),
               let raw = comps.queryItems?.first(where: { $0.name == "page" })?.value,
               let n = Int(raw), n > last {
                last = n
            } else if parts.count == 3, parts[0] == "genre", parts[1] == slug,
                      let n = Int(parts[2]), n > last {
                last = n
            }
        }
        return last
    }

    /// Series of a genre page: `a.show-card[href=/anime/<slug>]` (or legacy `.seriesListContainer`).
    static func parseGenrePage(_ html: String, baseURL: URL = AniworldClient.defaultBaseURL) -> [SeriesSummary] {
        guard let doc = try? SwiftSoup.parse(html) else { return [] }
        let newCards = (try? doc.select("a.show-card[href]").array()) ?? []
        if !newCards.isEmpty {
            var seen = Set<String>()
            var out: [SeriesSummary] = []
            for a in newCards {
                guard let href = try? a.attr("href"),
                      let slug = SearchParser.seriesSlug(href),
                      seen.insert(slug).inserted,
                      let url = Support.absoluteURL("/anime/\(slug)", base: baseURL) else { continue }
                let img = try? a.select("img").first()
                let alt = ((try? img?.attr("alt")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let h3 = ((try? a.select("h3").first()?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let title = h3.isEmpty ? alt : h3
                let cover = Support.imageSource(img).flatMap { Support.jpgMediaURL($0, base: baseURL) }
                out.append(SeriesSummary(slug: slug, title: title.isEmpty ? slug : title, url: url,
                                         description: "", coverURL: cover))
            }
            return out
        }

        guard let anchors = try? doc.select(".seriesListContainer a[href]") else { return [] }
        var seen = Set<String>()
        var out: [SeriesSummary] = []
        for a in anchors.array() {
            guard let href = try? a.attr("href"),
                  let slug = SearchParser.seriesSlug(Support.path(of: href)),
                  seen.insert(slug).inserted,
                  let url = Support.absoluteURL("/anime/stream/\(slug)", base: baseURL) else { continue }
            let title = (try? a.select("h3").first()?.text()) ?? ""
            let genre = (try? a.select("small").first()?.text()) ?? ""
            let cover = Support.imageSource(try? a.select("img").first()).flatMap { Support.absoluteURL($0, base: baseURL) }
            out.append(SeriesSummary(slug: slug, title: title.isEmpty ? slug : title, url: url,
                                     description: genre, coverURL: cover))
        }
        return out
    }

    /// Plain list pages (`/animes`): `li.series-item > a` (or legacy `#seriesContainer li a`).
    static func parseSeriesList(_ html: String, baseURL: URL = AniworldClient.defaultBaseURL) -> [SeriesSummary] {
        guard let doc = try? SwiftSoup.parse(html) else { return [] }
        let newAnchors = (try? doc.select("li.series-item a[href]").array()) ?? []
        let anchors: [Element]
        let isNew = !newAnchors.isEmpty
        if isNew {
            anchors = newAnchors
        } else {
            anchors = (try? doc.select("#seriesContainer li a[href]").array()) ?? []
        }
        var seen = Set<String>()
        var out: [SeriesSummary] = []
        for a in anchors {
            guard let href = try? a.attr("href"),
                  let slug = SearchParser.seriesSlug(href),
                  seen.insert(slug).inserted,
                  let url = Support.absoluteURL(isNew ? "/anime/\(slug)" : "/anime/stream/\(slug)", base: baseURL) else { continue }
            let title = ((try? a.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(SeriesSummary(slug: slug, title: title.isEmpty ? slug : title, url: url))
        }
        return out
    }
}
