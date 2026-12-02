import Foundation
import SwiftSoup

/// Calendar: parses `GET /api/calendar` JSON (`{ "YYYY-MM-DD": [...] }`) as well as the
/// legacy `/animekalender` HTML structure.
enum CalendarParser {
    private static let weekdays = ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"]

    static func parseJSON(_ data: Data, baseURL: URL = AniworldClient.defaultBaseURL,
                          calendar: Calendar = .current) -> [CalendarDay] {
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var days: [(dateKey: String, day: CalendarDay)] = []
        for key in dict.keys.sorted() {
            guard let rawItems = dict[key] as? [[String: Any]],
                  let dayDate = isoDate(key, calendar: calendar) else { continue }
            let heading = formatHeading(dayDate, calendar: calendar)
            var order: [String] = []
            var groups: [String: (series: SeriesSummary, releases: [CalendarRelease])] = [:]
            for item in rawItems {
                guard let urlPath = item["url"] as? String else { continue }
                let parts = Support.path(of: urlPath).split(separator: "/").map(String.init)
                guard parts.count >= 2, parts[0] == "anime" else { continue }
                let slug = parts[1] == "stream" ? (parts.count >= 3 ? parts[2] : "") : parts[1]
                guard !slug.isEmpty,
                      let seriesURL = Support.absoluteURL("/anime/\(slug)", base: baseURL) else { continue }
                let id = "\(heading)|/anime/\(slug)"
                let release = releaseFromJSON(item)
                if var group = groups[id] {
                    if !group.releases.contains(release) { group.releases.append(release) }
                    groups[id] = group
                    continue
                }
                let rawTitle = (item["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let title = Support.cleanHTMLText(rawTitle).isEmpty ? slug : Support.cleanHTMLText(rawTitle)
                let coverPath = (item["cover_url"] as? String)
                    ?? (item["poster"] as? String).map { "/media/images/channel/desktop/\($0)" }
                let cover = coverPath.flatMap { Support.jpgMediaURL($0, base: baseURL) }
                let series = SeriesSummary(slug: slug, title: title, url: seriesURL, coverURL: cover)
                order.append(id)
                groups[id] = (series, [release])
            }
            let entries = order.compactMap { id -> CalendarEntry? in
                guard let group = groups[id] else { return nil }
                let releases = sorted(group.releases)
                return CalendarEntry(id: id, series: group.series, info: info(for: releases), releases: releases)
            }
            if !entries.isEmpty {
                days.append((key, CalendarDay(title: heading, entries: entries, date: dayDate)))
            }
        }
        return days.sorted { $0.dateKey < $1.dateKey }.map(\.day)
    }

    private static func isoDate(_ raw: String, calendar: Calendar) -> Date? {
        guard let m = Support.match("^(\\d{4})-(\\d{2})-(\\d{2})$", in: raw),
              let y = Int(m[1]), let mo = Int(m[2]), let d = Int(m[3]) else { return nil }
        return calendar.date(from: DateComponents(year: y, month: mo, day: d))
    }

    private static func formatHeading(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.weekday, .day, .month, .year], from: date)
        let weekday = weekdays[((c.weekday ?? 1) - 1 + 7) % 7]
        return String(format: "%@, %02d.%02d.%04d", weekday, c.day ?? 0, c.month ?? 0, c.year ?? 0)
    }

    private static func releaseFromJSON(_ item: [String: Any]) -> CalendarRelease {
        let season = item["season"] as? Int
        let episode = item["episode"] as? Int
        let code: String
        if let season, let episode {
            code = season == 0 ? "Film \(episode)" : String(format: "S%02dE%02d", season, episode)
        } else {
            code = ""
        }
        let time = (item["time"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let trackKey = (item["track"] as? [String: Any])?["key"] as? String
        let langText = item["language"] as? String ?? ""
        let langID = item["language_id"] as? Int
        let language = trackKey.flatMap(EpisodeParser.classifyTrack)
            ?? langID.flatMap {
                switch $0 {
                case 1: return .germanDub
                case 2: return .englishSub
                case 3: return .germanSub
                default: return nil
                }
            }
            ?? EpisodeParser.classifyLanguage(langText)
        return CalendarRelease(code: code, language: language, time: time)
    }

    static func parse(_ html: String, baseURL: URL = AniworldClient.defaultBaseURL) -> [CalendarDay] {
        guard let doc = try? SwiftSoup.parse(html), let sections = try? doc.select("section.calendarList") else {
            return []
        }
        var days: [CalendarDay] = []
        for section in sections.array() {
            let title = ((try? section.select("h3").first()?.text()) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, let anchors = try? section.select(".seriesListContainer a[href]") else { continue }
            // One entry per series and day; the site lists every language as its own item.
            var order: [String] = []
            var groups: [String: (series: SeriesSummary, releases: [CalendarRelease])] = [:]
            for a in anchors.array() {
                guard let href = try? a.attr("href") else { continue }
                let path = Support.path(of: href)
                let parts = path.split(separator: "/").map(String.init)
                guard parts.count >= 3, parts[0] == "anime", parts[1] == "stream" else { continue }
                let slug = parts[2]
                let id = "\(title)|/anime/stream/\(slug)"
                let release = self.release(for: a)
                if var group = groups[id] {
                    if !group.releases.contains(release) { group.releases.append(release) }
                    groups[id] = group
                    continue
                }
                guard let url = Support.absoluteURL("/anime/stream/\(slug)", base: baseURL) else { continue }
                let name = ((try? a.select("h3").first()?.text()) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let cover = Support.imageSource(try? a.select("img").first())
                    .flatMap { Support.absoluteURL($0, base: baseURL) }
                let series = SeriesSummary(slug: slug, title: name.isEmpty ? slug : name, url: url, coverURL: cover)
                order.append(id)
                groups[id] = (series, [release])
            }
            let entries = order.compactMap { id -> CalendarEntry? in
                guard let group = groups[id] else { return nil }
                let releases = sorted(group.releases)
                return CalendarEntry(id: id, series: group.series, info: info(for: releases), releases: releases)
            }
            if !entries.isEmpty { days.append(CalendarDay(title: title, entries: entries, date: date(in: title))) }
        }
        return days
    }

    /// Start of the day named in a heading like "Donnerstag, 05.11.2026 (heute)".
    static func date(in title: String, calendar: Calendar = .current) -> Date? {
        guard let m = Support.match("(\\d{1,2})\\.(\\d{1,2})\\.(\\d{4})", in: title),
              let d = Int(m[1]), let mo = Int(m[2]), let y = Int(m[3]) else { return nil }
        return calendar.date(from: DateComponents(year: y, month: mo, day: d))
    }

    /// Code, time and language of one calendar item.
    private static func release(for anchor: Element) -> CalendarRelease {
        var code = ""
        var time = ""
        for small in (try? anchor.select("small").array()) ?? [] {
            let text = ((try? small.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if code.isEmpty, let m = Support.match("(S\\d+E\\d+)", in: text, options: [.caseInsensitive]) {
                code = m[1].uppercased()
            }
            if time.isEmpty, let m = Support.match("(\\d{1,2}:\\d{2})", in: text) {
                time = m[1]
            }
        }
        var language: StreamLanguage?
        for img in (try? anchor.select("img.flag").array()) ?? [] {
            language = EpisodeParser.classifyLanguage(
                (try? img.attr("data-src")) ?? "", (try? img.attr("src")) ?? "",
                (try? img.attr("alt")) ?? "", (try? img.attr("title")) ?? "")
            if language != nil { break }
        }
        return CalendarRelease(code: code, language: language, time: time)
    }

    /// German dub, German sub, English sub, unknown last; within a language by (season, episode)
    /// parsed from the code, then time. Unparsable codes keep their original order.
    private static func sorted(_ releases: [CalendarRelease]) -> [CalendarRelease] {
        func rank(_ l: StreamLanguage?) -> Int {
            switch l {
            case .germanDub: 0
            case .germanSub: 1
            case .englishSub: 2
            case nil: 3
            }
        }
        func key(_ r: CalendarRelease) -> (season: Int, episode: Int, time: String) {
            let upper = r.code.uppercased()
            if let m = Support.match("^S(\\d+)E(\\d+)$", in: upper),
               let s = Int(m[1]), let e = Int(m[2]) {
                return (s, e, r.time)
            }
            if let m = Support.match("^FILM\\s+(\\d+)$", in: upper), let e = Int(m[1]) {
                return (0, e, r.time)
            }
            return (Int.max, Int.max, "")
        }
        return releases.enumerated()
            .sorted { a, b in
                let ra = rank(a.element.language), rb = rank(b.element.language)
                if ra != rb { return ra < rb }
                let ka = key(a.element), kb = key(b.element)
                if ka.season != kb.season { return ka.season < kb.season }
                if ka.episode != kb.episode { return ka.episode < kb.episode }
                if ka.time != kb.time { return ka.time < kb.time }
                return a.offset < b.offset
            }
            .map(\.element)
    }

    /// "S01E02 GerDub · S01E05 GerSub/EngSub · 17:10": releases with the same code and time are
    /// merged unless one is the German dub (a dub is never merged with a sub, like in the UI);
    /// the time is appended once if all groups share it, else after each group.
    static func info(for releases: [CalendarRelease]) -> String {
        var groups: [(code: String, time: String, isDub: Bool, langs: [String])] = []
        for r in releases {
            let lang = r.language?.shortName
            let isDub = r.language == .germanDub
            if let i = groups.firstIndex(where: { $0.code == r.code && $0.time == r.time && $0.isDub == isDub }) {
                if let lang, !groups[i].langs.contains(lang) { groups[i].langs.append(lang) }
            } else {
                groups.append((r.code, r.time, isDub, lang.map { [$0] } ?? []))
            }
        }
        let times = Set(groups.map(\.time))
        let shared = times.count == 1 ? (times.first ?? "") : nil
        var parts = groups.map { g -> String in
            var p = [g.code, g.langs.joined(separator: "/")]
            if shared == nil { p.append(g.time) }
            return p.filter { !$0.isEmpty }.joined(separator: " ")
        }
        if let shared, !shared.isEmpty { parts.append(shared) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
