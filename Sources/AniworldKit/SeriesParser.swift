import Foundation
import SwiftSoup

/// Series landing page and season pages.
///
/// Seasons live at `/anime/<slug>/staffel-<n>` (with `staffel-0` for films, modelled as season 0).
/// Episodes of the active season appear in `#episode-nav` and `tr.episode-row`.
enum SeriesParser {
    private static let languageTags: Set<String> = ["ger", "gersub", "gerdub", "eng", "engsub", "engdub"]

    static func seasonPath(slug: String, season: Int) -> String {
        "/anime/\(slug)/staffel-\(season)"
    }

    private static func navHrefs(_ doc: Document) -> [String] {
        var paths: [String] = []
        if let anchors = try? doc.select("#season-nav a[href], #episode-nav a[href], div#stream a[href]") {
            for a in anchors.array() {
                if let href = try? a.attr("href") { paths.append(Support.path(of: href)) }
            }
        }
        if let rows = try? doc.select("tr.episode-row[onclick]") {
            for row in rows.array() {
                if let onclick = try? row.attr("onclick"), let path = onclickPath(onclick) {
                    paths.append(path)
                }
            }
        }
        return paths
    }

    private static func onclickPath(_ onclick: String) -> String? {
        guard let m = Support.match(#"window\.location\s*=\s*['"]([^'"]+)['"]"#, in: onclick) else { return nil }
        return Support.path(of: m[1])
    }

    /// Season numbers from the nav block (0 = films), films sorted last.
    static func parseSeasons(_ html: String, slug: String) -> [SeasonRef] {
        guard let doc = try? SwiftSoup.parse(html) else { return [] }
        let esc = NSRegularExpression.escapedPattern(for: slug)
        var found = Set<Int>()
        if let pills = try? doc.select("#season-nav a[data-season-pill]") {
            for a in pills.array() {
                if let raw = try? a.attr("data-season-pill"), let n = Int(raw) { found.insert(n) }
            }
        }
        for href in navHrefs(doc) {
            if let m = Support.match("^/anime/(?:stream/)?\(esc)/staffel-(\\d+)/?$", in: href), let n = Int(m[1]) {
                found.insert(n)
            } else if Support.match("^/anime/(?:stream/)?\(esc)/filme/?$", in: href) != nil {
                found.insert(0)
            }
        }
        let numbered = found.filter { $0 > 0 }.sorted()
        return (numbered + (found.contains(0) ? [0] : [])).map(SeasonRef.init(number:))
    }

    /// Episodes of `season` from that season page's nav block and episode table. Deduped, sorted.
    static func parseEpisodes(_ html: String, slug: String, season: Int,
                              baseURL: URL = AniworldClient.defaultBaseURL) -> [EpisodeRef] {
        guard let doc = try? SwiftSoup.parse(html) else { return [] }
        let esc = NSRegularExpression.escapedPattern(for: slug)
        let pattern = season == 0
            ? "^/anime/(?:stream/)?\(esc)/(?:staffel-0/episode-|filme/film-)(\\d+)/?$"
            : "^/anime/(?:stream/)?\(esc)/staffel-\(season)/episode-(\\d+)/?$"
        let titles = episodeTitles(doc)
        let upcoming = upcomingEpisodes(doc)
        var seen = Set<Int>()
        var out: [EpisodeRef] = []
        for href in navHrefs(doc) {
            guard let m = Support.match(pattern, in: href), let number = Int(m[1]), seen.insert(number).inserted,
                  let url = Support.absoluteURL(href, base: baseURL) else { continue }
            let note = upcoming[href]
            out.append(EpisodeRef(seriesSlug: slug, season: season, number: number,
                                  title: titles[href] ?? "", url: url,
                                  isUpcoming: note != nil, releaseNote: note.flatMap { $0.isEmpty ? nil : $0 }))
        }
        return out.sorted { $0.number < $1.number }
    }

    /// path -> release text ("" when unknown) of episodes the site lists as `upcoming`
    /// (announced, no hosters yet): `#episode-nav a.upcoming` and `tr.episode-row.upcoming`.
    private static func upcomingEpisodes(_ doc: Document) -> [String: String] {
        var out: [String: String] = [:]
        if let anchors = try? doc.select("#episode-nav a.upcoming[href]") {
            for a in anchors.array() {
                if let href = try? a.attr("href") { out[Support.path(of: href)] = "" }
            }
        }
        if let rows = try? doc.select("tr.episode-row.upcoming[onclick]") {
            for row in rows.array() {
                guard let onclick = try? row.attr("onclick"), let path = onclickPath(onclick) else { continue }
                let release = ((try? row.select(".badge-release").first()?.text()) ?? "")
                    .replacingOccurrences(of: "\u{00A0}", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                out[path] = release
            }
        }
        return out
    }

    /// path -> display title from `tr.episode-row` (or legacy `td.seasonEpisodeTitle`),
    /// preferring the German title and falling back to the original/English one.
    private static func episodeTitles(_ doc: Document) -> [String: String] {
        var out: [String: String] = [:]
        if let rows = try? doc.select("tr.episode-row[onclick]") {
            for row in rows.array() {
                guard let onclick = try? row.attr("onclick"), let path = onclickPath(onclick) else { continue }
                let ger = ((try? row.select("strong.episode-title-ger").first()?.text()) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let eng = ((try? row.select("span.episode-title-eng").first()?.text()) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let title = ger.isEmpty ? eng : ger
                if !title.isEmpty { out[path] = title }
            }
        }
        if let anchors = try? doc.select("td.seasonEpisodeTitle a[href]") {
            for a in anchors.array() {
                guard let href = try? a.attr("href") else { continue }
                let path = Support.path(of: href)
                guard out[path] == nil else { continue }
                let strong = (try? a.select("strong").first()?.text()) ?? ""
                let span = (try? a.select("span").first()?.text()) ?? ""
                let title = strong.isEmpty ? span : strong
                if !title.isEmpty { out[path] = title }
            }
        }
        return out
    }

    /// Full series page: title, description, cover, backdrop, genres, years, seasons.
    static func parseDetail(_ html: String, slug: String,
                            baseURL: URL = AniworldClient.defaultBaseURL) throws -> SeriesDetail {
        let doc = try SwiftSoup.parse(html)
        guard let title = try doc.select("h1.series-hero__title, div.series-title h1 span, h1[itemprop=name]").first()?.text(),
              !title.isEmpty else {
            throw AniworldError.parsing("series page has no title")
        }
        var description = ""
        if let descBody = try doc.select(".series-details [data-desc-body]").first() {
            description = try descBody.text()
        } else if let p = try doc.select("p.seri_des").first() {
            description = try p.attr("data-full-description")
            if description.isEmpty { description = try p.text() }
        }
        description = Support.cleanHTMLText(description)

        let cover = Support.imageSource(try doc.select(".series-hero__poster img, .seriesCoverBox img").first())
            .flatMap { Support.jpgMediaURL($0, base: baseURL) }

        var backdrop: URL?
        if let img = try doc.select(".backdrop-picture img").first(), let src = Support.imageSource(img) {
            backdrop = Support.jpgMediaURL(src, base: baseURL)
        } else if let style = try doc.select(".backdrop").first()?.attr("style"),
                  let m = Support.match("url\\(['\"]?([^'\")]+)['\"]?\\)", in: style) {
            backdrop = Support.absoluteURL(m[1], base: baseURL)
        }

        var genres: [String] = []
        var genreRefs: [GenreRef] = []
        let genreAnchors = try doc.select(#".series-hero__genres a[href^="/genre/"], .series-hero__meta-genres a[href^="/genre/"], .genres a.genreButton, .genres a[itemprop=genre]"#)
        for a in genreAnchors.array() {
            let g = try a.text().trimmingCharacters(in: .whitespacesAndNewlines)
            if languageTags.contains(g.lowercased()) { continue }
            if !g.isEmpty, !genres.contains(g) { genres.append(g) }
            if !g.isEmpty, let ref = GenreParser.genreRef(href: try a.attr("href"), name: g),
               !genreRefs.contains(where: { $0.slug == ref.slug }) {
                genreRefs.append(ref)
            }
        }

        var ageRating: Int?
        if let meta = try doc.select(".series-hero__meta").first(),
           let m = Support.match(#"\bFSK\s*(\d+)\b"#, in: try meta.text(), options: [.caseInsensitive]) {
            ageRating = Int(m[1])
        } else if let fsk = try doc.select("[data-fsk]").first(),
                  let v = Int(try fsk.attr("data-fsk").trimmingCharacters(in: .whitespaces)) {
            ageRating = v
        } else if let span = try doc.select(".fsk span").first(),
                  let m = Support.match("(\\d+)", in: try span.text()) {
            ageRating = Int(m[1])
        }

        var startYear: Int?
        var endYear: Int?
        if let yearLinks = try? doc.select(#".series-hero__meta a[href^="/jahr/"]"#).array(), !yearLinks.isEmpty {
            let years = yearLinks.compactMap { a -> Int? in
                guard let text = try? a.text(), let m = Support.match("(\\d{4})", in: text) else { return nil }
                return Int(m[1])
            }
            startYear = years.first
            if years.count >= 2 { endYear = years[1] }
        } else {
            func year(_ prop: String) -> Int? {
                guard let text = try? doc.select("[itemprop=\(prop)]").first()?.text() else { return nil }
                return Support.match("(\\d{4})", in: text).flatMap { Int($0[1]) }
            }
            startYear = year("startDate")
            endYear = year("endDate")
        }

        let url = Support.absoluteURL("/anime/\(slug)", base: baseURL)!
        let summary = SeriesSummary(slug: slug, title: title, url: url, description: description, coverURL: cover)
        return SeriesDetail(summary: summary, description: description, coverURL: cover, backdropURL: backdrop,
                            genres: genres, startYear: startYear, endYear: endYear,
                            seasons: parseSeasons(html, slug: slug),
                            ageRating: ageRating, genreRefs: genreRefs)
    }
}
