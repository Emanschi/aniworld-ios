import Foundation

// Shared contract between AniworldKit and the app. Add fields only with defaults;
// do not rename or remove existing ones.

/// Audio/subtitle variant offered by aniworld.to.
public enum StreamLanguage: String, Codable, Hashable, Sendable, CaseIterable {
    case germanDub = "ger-dub"
    case germanSub = "ger-sub"
    case englishSub = "eng-sub"

    public var displayName: String {
        switch self {
        case .germanDub: "Deutsch"
        case .germanSub: "Deutsch (Untertitel)"
        case .englishSub: "Englisch (Untertitel)"
        }
    }

    public var shortName: String {
        switch self {
        case .germanDub: "GerDub"
        case .germanSub: "GerSub"
        case .englishSub: "EngSub"
        }
    }
}

/// A series as it appears in search results, lists and the library.
public struct SeriesSummary: Identifiable, Hashable, Codable, Sendable {
    public var slug: String
    public var title: String
    public var url: URL
    public var description: String
    public var coverURL: URL?

    public var id: String { slug }

    public init(slug: String, title: String, url: URL, description: String = "", coverURL: URL? = nil) {
        self.slug = slug
        self.title = title
        self.url = url
        self.description = description
        self.coverURL = coverURL
    }

    private enum CodingKeys: String, CodingKey { case slug, title, url, description, coverURL }

    /// Drops cover links from the old site design while decoding (favorites, history, downloads and
    /// sync data saved before the redesign); views then look up the current cover.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slug = try c.decode(String.self, forKey: .slug)
        title = try c.decode(String.self, forKey: .title)
        url = try c.decode(URL.self, forKey: .url)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        let cover = try c.decodeIfPresent(URL.self, forKey: .coverURL)
        coverURL = Self.isLegacyCover(cover) ? nil : cover
    }

    /// Cover links of the old aniworld.to design (`/public/img/cover/...`) answer with 404 since the redesign.
    public static func isLegacyCover(_ url: URL?) -> Bool {
        url?.path.hasPrefix("/public/img/") == true
    }
}

/// A season entry. `number == 0` is the films section.
public struct SeasonRef: Identifiable, Hashable, Codable, Sendable {
    public var number: Int
    public var id: Int { number }
    public var isFilms: Bool { number == 0 }
    public var title: String { isFilms ? "Filme" : "Staffel \(number)" }

    public init(number: Int) { self.number = number }
}

/// Full series page data.
public struct SeriesDetail: Hashable, Codable, Sendable {
    public var summary: SeriesSummary
    public var description: String
    public var coverURL: URL?
    public var backdropURL: URL?
    public var genres: [String]
    public var startYear: Int?
    public var endYear: Int?
    public var seasons: [SeasonRef]
    /// FSK age rating in years (0, 6, 12, 16, 18), nil when the page shows none.
    public var ageRating: Int?
    /// Genres with their site slugs (language pseudo-genres excluded).
    public var genreRefs: [GenreRef]

    public init(summary: SeriesSummary, description: String, coverURL: URL?, backdropURL: URL? = nil,
                genres: [String] = [], startYear: Int? = nil, endYear: Int? = nil, seasons: [SeasonRef],
                ageRating: Int? = nil, genreRefs: [GenreRef] = []) {
        self.summary = summary
        self.description = description
        self.coverURL = coverURL
        self.backdropURL = backdropURL
        self.genres = genres
        self.startYear = startYear
        self.endYear = endYear
        self.seasons = seasons
        self.ageRating = ageRating
        self.genreRefs = genreRefs
    }

    private enum CodingKeys: String, CodingKey {
        case summary, description, coverURL, backdropURL, genres, startYear, endYear, seasons, ageRating, genreRefs
    }

    /// Tolerant decoding so JSON stored by older versions (without the newer keys) still loads.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.summary = try c.decode(SeriesSummary.self, forKey: .summary)
        self.description = try c.decode(String.self, forKey: .description)
        self.coverURL = try c.decodeIfPresent(URL.self, forKey: .coverURL)
        self.backdropURL = try c.decodeIfPresent(URL.self, forKey: .backdropURL)
        self.genres = try c.decodeIfPresent([String].self, forKey: .genres) ?? []
        self.startYear = try c.decodeIfPresent(Int.self, forKey: .startYear)
        self.endYear = try c.decodeIfPresent(Int.self, forKey: .endYear)
        self.seasons = try c.decodeIfPresent([SeasonRef].self, forKey: .seasons) ?? []
        self.ageRating = try c.decodeIfPresent(Int.self, forKey: .ageRating)
        self.genreRefs = try c.decodeIfPresent([GenreRef].self, forKey: .genreRefs) ?? []
    }
}

/// A genre as listed on the site (`/genre/<slug>`).
public struct GenreRef: Identifiable, Hashable, Codable, Sendable {
    public var slug: String
    public var name: String
    public var id: String { slug }

    public init(slug: String, name: String) {
        self.slug = slug
        self.name = name
    }
}

/// One release entry of the anime calendar (one series on one day, all its languages).
public struct CalendarEntry: Identifiable, Hashable, Sendable {
    public var id: String
    public var series: SeriesSummary
    /// Short info line, e.g. "S02E05 · 18:00" (may be empty).
    public var info: String
    /// The releases of this series on that day, one per language (dub first, then subs).
    /// The site lists every language separately and the dub usually lags behind the subs.
    public var releases: [CalendarRelease]

    public init(id: String, series: SeriesSummary, info: String, releases: [CalendarRelease] = []) {
        self.id = id
        self.series = series
        self.info = info
        self.releases = releases
    }
}

/// One language variant of a calendar release, e.g. "S01E05" with German subtitles at 17:10.
public struct CalendarRelease: Hashable, Sendable {
    /// "S01E05" (may be empty).
    public var code: String
    /// nil when the flag couldn't be recognised.
    public var language: StreamLanguage?
    /// "17:10" (may be empty).
    public var time: String

    public init(code: String, language: StreamLanguage?, time: String) {
        self.code = code
        self.language = language
        self.time = time
    }
}

/// One day of the anime calendar.
public struct CalendarDay: Identifiable, Hashable, Sendable {
    /// Raw heading of the site, e.g. "Donnerstag, 05.11.2026 (heute)".
    public var title: String
    public var entries: [CalendarEntry]
    /// Day parsed from `title` (start of day in the current calendar), nil if unreadable.
    public var date: Date?
    public var id: String { title }

    public init(title: String, entries: [CalendarEntry], date: Date? = nil) {
        self.title = title
        self.entries = entries
        self.date = date
    }

    private static let weekdays = ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"]

    /// "Heute", "Morgen", "Gestern" or "Freitag, 06.11."; falls back to the raw title.
    public func displayTitle(now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date else { return title }
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case 0: return "Heute"
        case 1: return "Morgen"
        case -1: return "Gestern"
        default:
            let c = calendar.dateComponents([.weekday, .day, .month], from: date)
            let name = Self.weekdays[((c.weekday ?? 1) - 1 + 7) % 7]
            return name + ", " + String(format: "%02d.%02d.", c.day ?? 0, c.month ?? 0)
        }
    }
}

/// A single playable episode or film.
public struct EpisodeRef: Identifiable, Hashable, Codable, Sendable {
    public var seriesSlug: String
    public var season: Int
    public var number: Int
    public var title: String
    public var url: URL
    /// Announced but not released yet (`upcoming` on the site): shown as "Demnächst", not playable.
    public var isUpcoming: Bool
    /// Release text of an upcoming episode as the site shows it, e.g. "Freitag, 11.12.2026 ~13:10 Uhr".
    public var releaseNote: String?

    public var id: String { "\(seriesSlug)-s\(season)e\(number)" }

    /// "S01E03" or "Film 2".
    public var code: String {
        season == 0 ? "Film \(number)" : String(format: "S%02dE%02d", season, number)
    }

    public init(seriesSlug: String, season: Int, number: Int, title: String = "", url: URL,
                isUpcoming: Bool = false, releaseNote: String? = nil) {
        self.seriesSlug = seriesSlug
        self.season = season
        self.number = number
        self.title = title
        self.url = url
        self.isUpcoming = isUpcoming
        self.releaseNote = releaseNote
    }

    private enum CodingKeys: String, CodingKey {
        case seriesSlug, season, number, title, url, isUpcoming, releaseNote
    }

    /// Older stored data has no upcoming fields; they default to a released episode.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        seriesSlug = try c.decode(String.self, forKey: .seriesSlug)
        season = try c.decode(Int.self, forKey: .season)
        number = try c.decode(Int.self, forKey: .number)
        title = try c.decode(String.self, forKey: .title)
        url = try c.decode(URL.self, forKey: .url)
        isUpcoming = try c.decodeIfPresent(Bool.self, forKey: .isUpcoming) ?? false
        releaseNote = try c.decodeIfPresent(String.self, forKey: .releaseNote)
    }

    // Equality and hashing ignore the release state, so a stored episode still matches the same
    // episode after it was released.
    public static func == (lhs: EpisodeRef, rhs: EpisodeRef) -> Bool {
        lhs.seriesSlug == rhs.seriesSlug && lhs.season == rhs.season && lhs.number == rhs.number
            && lhs.title == rhs.title && lhs.url == rhs.url
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(seriesSlug)
        hasher.combine(season)
        hasher.combine(number)
        hasher.combine(title)
        hasher.combine(url)
    }
}

/// One hoster entry on an episode page.
public struct HosterLink: Hashable, Codable, Sendable {
    public var name: String
    /// nil when the page's language key could not be classified.
    public var language: StreamLanguage?
    public var languageKey: Int
    public var redirectURL: URL

    public init(name: String, language: StreamLanguage?, languageKey: Int, redirectURL: URL) {
        self.name = name
        self.language = language
        self.languageKey = languageKey
        self.redirectURL = redirectURL
    }
}

/// The final stream handed to AVPlayer. `headers` must be sent with every request
/// (master playlist, variants and segments) — the CDNs check Referer/User-Agent.
public struct ResolvedStream: Hashable, Sendable {
    public var url: URL
    public var headers: [String: String]
    public var hoster: String
    public var language: StreamLanguage?

    public init(url: URL, headers: [String: String], hoster: String, language: StreamLanguage?) {
        self.url = url
        self.headers = headers
        self.hoster = hoster
        self.language = language
    }
}

/// User preferences that influence stream resolution.
public struct StreamPreferences: Hashable, Codable, Sendable {
    public var languagePriority: [StreamLanguage]
    public var hosterPriority: [String]

    public static let `default` = StreamPreferences(
        languagePriority: [.germanDub, .germanSub, .englishSub],
        hosterPriority: ["VOE", "Vidmoly"]
    )

    public init(languagePriority: [StreamLanguage], hosterPriority: [String]) {
        self.languagePriority = languagePriority
        self.hosterPriority = hosterPriority
    }
}

/// A titled row of series for the home screen (e.g. "Neue Episoden", "Beliebt").
public struct HomeSection: Identifiable, Hashable, Sendable {
    public var title: String
    public var items: [SeriesSummary]
    public var id: String { title }

    public init(title: String, items: [SeriesSummary]) {
        self.title = title
        self.items = items
    }
}

public enum AniworldError: Error, Equatable, Sendable {
    case cloudflareChallenge(URL)
    case http(status: Int, url: URL)
    case parsing(String)
    case noPlayableStream
    case cancelled
}

/// Type of segment returned by skip time services.
public enum SkipType: String, Codable, Hashable, Sendable, CaseIterable {
    case op = "op"
    case ed = "ed"
    case mixedOp = "mixed-op"
    case mixedEd = "mixed-ed"
    case recap = "recap"

    public var displayName: String {
        switch self {
        case .op, .mixedOp: "Intro"
        case .ed, .mixedEd: "Outro"
        case .recap: "Rückblick"
        }
    }

    public var buttonTitle: String {
        switch self {
        case .op, .mixedOp: "Intro überspringen"
        case .ed, .mixedEd: "Outro überspringen"
        case .recap: "Rückblick überspringen"
        }
    }

    public var isOpening: Bool {
        self == .op || self == .mixedOp
    }

    public var isEnding: Bool {
        self == .ed || self == .mixedEd
    }

    public var isRecap: Bool {
        self == .recap
    }
}

/// A time interval in seconds for an intro, outro or recap.
public struct SkipInterval: Hashable, Codable, Sendable {
    public var startTime: Double
    public var endTime: Double

    public var duration: Double { max(0, endTime - startTime) }

    public init(startTime: Double, endTime: Double) {
        self.startTime = startTime
        self.endTime = endTime
    }
}

/// A skip segment for an episode.
public struct SkipTime: Identifiable, Hashable, Codable, Sendable {
    public var skipId: String
    public var skipType: SkipType
    public var interval: SkipInterval
    public var episodeLength: Double

    public var id: String { skipId }

    public init(skipId: String, skipType: SkipType, interval: SkipInterval, episodeLength: Double = 0) {
        self.skipId = skipId
        self.skipType = skipType
        self.interval = interval
        self.episodeLength = episodeLength
    }
}
