import Foundation

/// One continuous stretch of watching a single episode (the raw data behind the statistics).
public struct WatchSession: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var seriesSlug: String
    public var seriesTitle: String
    public var coverURL: URL?
    /// 0 = films.
    public var season: Int
    public var episode: Int
    public var language: StreamLanguage?
    public var hoster: String
    public var startedAt: Date
    public var endedAt: Date
    /// Real time the video was actually playing (not the media distance at higher speeds).
    public var watchedSeconds: Double
    /// Average playback speed while playing (1.0 = normal).
    public var playbackRate: Double
    public var episodeDuration: Double
    /// The episode reached at least 90 % (or played to its end).
    public var completed: Bool
    /// Media seconds skipped through intro / outro / recap skips.
    public var skippedSeconds: Double
    /// Played from a download.
    public var wasOffline: Bool
    public var deviceID: String
    /// Bytes loaded over Wi-Fi / Ethernet while streaming this session (nil = not measured, old data).
    public var bytesWiFi: Int64?
    /// Bytes loaded over mobile data (or another metered connection) while streaming this session.
    public var bytesCellular: Int64?

    public init(id: String = UUID().uuidString, seriesSlug: String, seriesTitle: String, coverURL: URL? = nil,
                season: Int, episode: Int, language: StreamLanguage? = nil, hoster: String = "",
                startedAt: Date, endedAt: Date, watchedSeconds: Double, playbackRate: Double = 1,
                episodeDuration: Double = 0, completed: Bool = false, skippedSeconds: Double = 0,
                wasOffline: Bool = false, deviceID: String = "",
                bytesWiFi: Int64? = nil, bytesCellular: Int64? = nil) {
        self.id = id
        self.seriesSlug = seriesSlug
        self.seriesTitle = seriesTitle
        self.coverURL = coverURL
        self.season = season
        self.episode = episode
        self.language = language
        self.hoster = hoster
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.watchedSeconds = watchedSeconds
        self.playbackRate = playbackRate
        self.episodeDuration = episodeDuration
        self.completed = completed
        self.skippedSeconds = skippedSeconds
        self.wasOffline = wasOffline
        self.deviceID = deviceID
        self.bytesWiFi = bytesWiFi
        self.bytesCellular = bytesCellular
    }

    /// Identifies the episode independent of the session ("slug-s1e3").
    public var episodeKey: String { "\(seriesSlug)-s\(season)e\(episode)" }

    private enum CodingKeys: String, CodingKey {
        case id, season, hoster
        case seriesSlug = "slug", seriesTitle = "title", coverURL = "cover", episode = "ep"
        case language = "lang", startedAt = "start", endedAt = "end", watchedSeconds = "watched"
        case playbackRate = "rate", episodeDuration = "dur", completed = "done", skippedSeconds = "skipped"
        case wasOffline = "offline", deviceID = "device"
        case bytesWiFi = "bw", bytesCellular = "bc"
    }

    /// Tolerant decoding: only the identifying fields are required.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        seriesSlug = try c.decode(String.self, forKey: .seriesSlug)
        seriesTitle = try c.decodeIfPresent(String.self, forKey: .seriesTitle) ?? seriesSlug
        let cover = try c.decodeIfPresent(URL.self, forKey: .coverURL)
        coverURL = SeriesSummary.isLegacyCover(cover) ? nil : cover
        season = try c.decodeIfPresent(Int.self, forKey: .season) ?? 1
        episode = try c.decodeIfPresent(Int.self, forKey: .episode) ?? 1
        language = try c.decodeIfPresent(StreamLanguage.self, forKey: .language)
        hoster = try c.decodeIfPresent(String.self, forKey: .hoster) ?? ""
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        endedAt = try c.decodeIfPresent(Date.self, forKey: .endedAt) ?? startedAt
        watchedSeconds = try c.decodeIfPresent(Double.self, forKey: .watchedSeconds) ?? 0
        playbackRate = try c.decodeIfPresent(Double.self, forKey: .playbackRate) ?? 1
        episodeDuration = try c.decodeIfPresent(Double.self, forKey: .episodeDuration) ?? 0
        completed = try c.decodeIfPresent(Bool.self, forKey: .completed) ?? false
        skippedSeconds = try c.decodeIfPresent(Double.self, forKey: .skippedSeconds) ?? 0
        wasOffline = try c.decodeIfPresent(Bool.self, forKey: .wasOffline) ?? false
        deviceID = try c.decodeIfPresent(String.self, forKey: .deviceID) ?? ""
        bytesWiFi = try c.decodeIfPresent(Int64.self, forKey: .bytesWiFi)
        bytesCellular = try c.decodeIfPresent(Int64.self, forKey: .bytesCellular)
    }

    /// Measured data volume of this session (0 when nothing was measured).
    public var totalBytes: Int64 { (bytesWiFi ?? 0) + (bytesCellular ?? 0) }
}

/// Data volume of downloads for one day on one device (downloads are not watch sessions).
/// The counters only grow, so on a merge the entry with the larger total wins.
public struct DataUsageEntry: Codable, Hashable, Identifiable, Sendable {
    /// "<deviceID>-dl-<day>"; one entry per device and day.
    public var id: String
    /// Start of the day the bytes were loaded.
    public var day: Date
    public var wifiBytes: Int64
    public var cellularBytes: Int64
    public var deviceID: String
    /// Last change; used for the statistics reset and retention.
    public var updatedAt: Date

    public init(id: String, day: Date, wifiBytes: Int64 = 0, cellularBytes: Int64 = 0,
                deviceID: String = "", updatedAt: Date) {
        self.id = id
        self.day = day
        self.wifiBytes = wifiBytes
        self.cellularBytes = cellularBytes
        self.deviceID = deviceID
        self.updatedAt = updatedAt
    }

    public var totalBytes: Int64 { wifiBytes + cellularBytes }

    private enum CodingKeys: String, CodingKey {
        case id, day, deviceID = "device", wifiBytes = "bw", cellularBytes = "bc", updatedAt = "upd"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        day = try c.decode(Date.self, forKey: .day)
        wifiBytes = try c.decodeIfPresent(Int64.self, forKey: .wifiBytes) ?? 0
        cellularBytes = try c.decodeIfPresent(Int64.self, forKey: .cellularBytes) ?? 0
        deviceID = try c.decodeIfPresent(String.self, forKey: .deviceID) ?? ""
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? day
    }
}

/// Genres and age rating of a series, remembered so statistics can show favourite genres.
public struct SeriesMeta: Codable, Hashable, Sendable {
    public var genres: [String]
    public var ageRating: Int?
    public var updatedAt: Date

    public init(genres: [String], ageRating: Int?, updatedAt: Date) {
        self.genres = genres
        self.ageRating = ageRating
        self.updatedAt = updatedAt
    }
}

/// The syncable part of the statistics.
public struct StatsState: Codable, Hashable, Sendable {
    public var sessions: [WatchSession]
    /// slug → genres / age rating.
    public var seriesMeta: [String: SeriesMeta]
    /// Time of the last "Statistik zurücksetzen"; sessions that ended at or before it are dropped.
    public var resetAt: Date?
    /// Download data volume per device and day (absent in files written by older versions).
    public var dataUsage: [DataUsageEntry]
    /// Set when this device deliberately kept its own statistics against a newer reset ("Dieses Gerät
    /// behalten"). Sessions of a state whose `restoredAt` is newer than the merged `resetAt` survive
    /// that reset. Older app versions ignore the field.
    public var restoredAt: Date?

    public init(sessions: [WatchSession] = [], seriesMeta: [String: SeriesMeta] = [:], resetAt: Date? = nil,
                dataUsage: [DataUsageEntry] = [], restoredAt: Date? = nil) {
        self.sessions = sessions
        self.seriesMeta = seriesMeta
        self.resetAt = resetAt
        self.dataUsage = dataUsage
        self.restoredAt = restoredAt
    }

    private enum CodingKeys: String, CodingKey { case sessions, seriesMeta, resetAt, dataUsage, restoredAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessions = try c.decodeIfPresent([WatchSession].self, forKey: .sessions) ?? []
        seriesMeta = try c.decodeIfPresent([String: SeriesMeta].self, forKey: .seriesMeta) ?? [:]
        resetAt = try c.decodeIfPresent(Date.self, forKey: .resetAt)
        dataUsage = try c.decodeIfPresent([DataUsageEntry].self, forKey: .dataUsage) ?? []
        restoredAt = try c.decodeIfPresent(Date.self, forKey: .restoredAt)
    }
}

/// Pure merge of statistics from several devices.
///
/// - sessions: union by `id`; on the same id the newer `endedAt` wins (then more watched time, then
///   a deterministic tie-break), so the result does not depend on the order of the inputs;
/// - `resetAt`: the newest reset wins and every session that ended at or before it is dropped,
///   except sessions of a state whose `restoredAt` is newer than that reset;
/// - sessions older than `retention` are dropped;
/// - series meta: per slug the newer `updatedAt` wins;
/// - data usage: union by `id`; the entry with the larger total wins (counters only grow), entries
///   last updated at or before the reset / older than `retention` are dropped.
public enum StatsMerge {
    public static let retention: TimeInterval = 730 * 24 * 3600

    public static func merge(_ states: [StatsState], now: Date = Date()) -> StatsState {
        let reset: Date? = states.compactMap { $0.resetAt }.max()
        let retentionFloor: Date = now.addingTimeInterval(-retention)
        let resetFloor: Date = max(reset ?? Date.distantPast, retentionFloor)
        func survivesReset(_ state: StatsState) -> Bool {
            guard let reset, let restored = state.restoredAt else { return false }
            return restored > reset
        }

        var best: [String: WatchSession] = [:]
        for state in states {
            let floor: Date = survivesReset(state) ? retentionFloor : resetFloor
            for session in state.sessions where session.endedAt > floor {
                if let current = best[session.id] {
                    if isBetter(session, than: current) { best[session.id] = session }
                } else {
                    best[session.id] = session
                }
            }
        }
        let sessions: [WatchSession] = best.values.sorted { (a: WatchSession, b: WatchSession) -> Bool in
            a.startedAt != b.startedAt ? a.startedAt < b.startedAt : a.id < b.id
        }

        var meta: [String: SeriesMeta] = [:]
        for state in states {
            // A reset also forgets genre info recorded before it.
            let keepsAll = survivesReset(state)
            for (slug, value) in state.seriesMeta where keepsAll || (reset.map({ value.updatedAt > $0 }) ?? true) {
                if let current = meta[slug] {
                    let newer = value.updatedAt > current.updatedAt
                    let tie = value.updatedAt == current.updatedAt
                        && value.genres.joined(separator: ",") > current.genres.joined(separator: ",")
                    if newer || tie { meta[slug] = value }
                } else {
                    meta[slug] = value
                }
            }
        }

        var usage: [String: DataUsageEntry] = [:]
        for state in states {
            let floor: Date = survivesReset(state) ? retentionFloor : resetFloor
            for entry in state.dataUsage where entry.updatedAt > floor {
                if let current = usage[entry.id] {
                    if isBetter(entry, than: current) { usage[entry.id] = entry }
                } else {
                    usage[entry.id] = entry
                }
            }
        }
        let dataUsage: [DataUsageEntry] = usage.values.sorted { (a: DataUsageEntry, b: DataUsageEntry) -> Bool in
            a.day != b.day ? a.day < b.day : a.id < b.id
        }
        let restored: Date? = states.filter { survivesReset($0) }.compactMap { $0.restoredAt }.max()
        return StatsState(sessions: sessions, seriesMeta: meta, resetAt: reset, dataUsage: dataUsage,
                          restoredAt: restored)
    }

    private static func isBetter(_ a: DataUsageEntry, than b: DataUsageEntry) -> Bool {
        if a.totalBytes != b.totalBytes { return a.totalBytes > b.totalBytes }
        if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
        if a.wifiBytes != b.wifiBytes { return a.wifiBytes > b.wifiBytes }
        return a.deviceID > b.deviceID
    }

    private static func isBetter(_ a: WatchSession, than b: WatchSession) -> Bool {
        if a.endedAt != b.endedAt { return a.endedAt > b.endedAt }
        if a.watchedSeconds != b.watchedSeconds { return a.watchedSeconds > b.watchedSeconds }
        if a.skippedSeconds != b.skippedSeconds { return a.skippedSeconds > b.skippedSeconds }
        if a.completed != b.completed { return a.completed }
        if a.totalBytes != b.totalBytes { return a.totalBytes > b.totalBytes }
        return a.deviceID > b.deviceID
    }
}
