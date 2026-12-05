import Foundation
import SwiftSoup

/// Start page rows: `section.v2-section` shelves (`a.v2-poster` and `div.v2-listcard` / `a.v2-row`),
/// with a legacy fallback (`div.pageTitle15 > h2` + `div.previews` / `.coverListItem`).
enum HomeParser {
    static func parse(_ html: String, baseURL: URL = AniworldClient.defaultBaseURL) -> [HomeSection] {
        guard let doc = try? SwiftSoup.parse(html) else { return [] }
        let v2 = parseV2(doc, baseURL: baseURL)
        if !v2.isEmpty { return v2 }
        return parseLegacy(doc, baseURL: baseURL)
    }

    private static func parseV2(_ doc: Document, baseURL: URL) -> [HomeSection] {
        guard let sections = try? doc.select("section.v2-section") else { return [] }
        var out: [HomeSection] = []
        for section in sections.array() {
            if let cards = try? section.select("div.v2-listcard"), !cards.isEmpty() {
                for card in cards.array() {
                    let title = ((try? card.select("h3.v2-listcard__title").first()?.text()) ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !title.isEmpty, let anchors = try? card.select("a.v2-row[href]") else { continue }
                    let items = parseAnchors(anchors.array(), titleSel: ".v2-row__title",
                                             metaSel: ".v2-row__meta", baseURL: baseURL)
                    if !items.isEmpty { out.append(HomeSection(title: title, items: items)) }
                }
                continue
            }
            let title = ((try? section.select("h2.v2-head__title").first()?.text()) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            // Tabbed sections (e.g. "Angesagt") repeat shows across panes; read only the active pane.
            let container: Element
            if let activePane = try? section.select(".tab-pane.active").first() {
                container = activePane
            } else {
                container = section
            }
            guard let anchors = try? container.select("a.v2-poster[href]") else { continue }
            let items = parseAnchors(anchors.array(), titleSel: ".v2-poster__title",
                                     metaSel: ".v2-poster__sub, .v2-poster__meta", baseURL: baseURL)
            if !items.isEmpty { out.append(HomeSection(title: title, items: items)) }
        }
        return out
    }

    private static func parseAnchors(_ anchors: [Element], titleSel: String, metaSel: String,
                                     baseURL: URL) -> [SeriesSummary] {
        var seen = Set<String>()
        var items: [SeriesSummary] = []
        for a in anchors {
            guard let href = try? a.attr("href"),
                  let slug = SearchParser.seriesSlug(href),
                  seen.insert(slug).inserted,
                  let url = Support.absoluteURL("/anime/\(slug)", base: baseURL) else { continue }
            let titleEl = try? a.select(titleSel).first()
            let titleAttr = ((try? titleEl?.attr("title")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let titleText = ((try? titleEl?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = titleAttr.isEmpty ? titleText : titleAttr
            let meta = ((try? a.select(metaSel).first()?.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let cover = Support.imageSource(try? a.select("img").first())
                .flatMap { Support.jpgMediaURL($0, base: baseURL) }
            items.append(SeriesSummary(slug: slug, title: name.isEmpty ? slug : name, url: url,
                                       description: meta, coverURL: cover))
        }
        return items
    }

    private static func parseLegacy(_ doc: Document, baseURL: URL) -> [HomeSection] {
        guard let headers = try? doc.select("div.pageTitle15") else { return [] }
        var sections: [HomeSection] = []
        for header in headers.array() {
            guard let title = try? header.select("h2").first()?.text(), !title.isEmpty,
                  let previews = try? header.nextElementSibling(), previews.hasClass("previews") else { continue }
            var seen = Set<String>()
            var items: [SeriesSummary] = []
            for item in (try? previews.select(".coverListItem").array()) ?? [] {
                guard let a = try? item.select("a[href]").first(),
                      let slug = SearchParser.seriesSlug(Support.path(of: (try? a.attr("href")) ?? "")),
                      seen.insert(slug).inserted,
                      let url = Support.absoluteURL("/anime/stream/\(slug)", base: baseURL) else { continue }
                let name = (try? a.select("h3").first()?.text()) ?? ""
                let genre = (try? a.select("small").first()?.text()) ?? ""
                let cover = Support.imageSource(try? a.select("img").first())
                    .flatMap { Support.absoluteURL($0, base: baseURL) }
                items.append(SeriesSummary(slug: slug, title: name.isEmpty ? slug : name, url: url,
                                           description: genre, coverURL: cover))
            }
            if !items.isEmpty { sections.append(HomeSection(title: title, items: items)) }
        }
        return sections
    }
}
