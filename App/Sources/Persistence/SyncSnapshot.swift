import Foundation
import AniworldKit

/// A preferred stream language with the time it was chosen (for last-writer-wins).
struct LanguageChoice: Codable, Hashable, Sendable {
    var language: StreamLanguage
    var updatedAt: Date
}

/// The syncable part of the library as a plain value (no device information).
struct LibraryState: Codable, Equatable, Sendable {
    var favorites: [FavoriteEntry] = []
    /// slug → time the favorite was removed.
    var favoriteTombstones: [String: Date] = [:]
    var history: [WatchEntry] = []
    /// slug → time the history entry was removed.
    var historyTombstones: [String: Date] = [:]
    /// Time the whole history was cleared.
    var historyClearedAt: Date?
    /// Progress per `EpisodeRef.id`.
    var progress: [String: EpisodeProgress] = [:]
    /// Preferred language per series slug.
    var languages: [String: LanguageChoice] = [:]
    /// Time of the last "reset everything".
    var resetAt: Date?
    /// User-defined intro/outro times (key = `CustomSkip.key`).
    var customSkips: [CustomSkip] = []
    /// key → time the custom entry was removed.
    var customSkipTombstones: [String: Date] = [:]
    /// Own intro lengths (key = `IntroLength.key`). Optional addition since 0.6.1.
    var introLengths: [IntroLength] = []
    var introLengthTombstones: [String: Date] = [:]
}

extension LibraryState {
    enum CodingKeys: String, CodingKey {
        case favorites, favoriteTombstones, history, historyTombstones, historyClearedAt, progress
        case languages, resetAt, customSkips, customSkipTombstones, introLengths, introLengthTombstones
    }

    /// Tolerant towards backups of older versions (missing keys) and single unreadable entries.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        favorites = c.lossyArray(FavoriteEntry.self, forKey: .favorites)
        favoriteTombstones = c.lossyDictionary(Date.self, forKey: .favoriteTombstones)
        history = c.lossyArray(WatchEntry.self, forKey: .history)
        historyTombstones = c.lossyDictionary(Date.self, forKey: .historyTombstones)
        historyClearedAt = c.lossyValue(Date.self, forKey: .historyClearedAt)
        progress = c.lossyDictionary(EpisodeProgress.self, forKey: .progress)
        languages = c.lossyDictionary(LanguageChoice.self, forKey: .languages)
        resetAt = c.lossyValue(Date.self, forKey: .resetAt)
        customSkips = c.lossyArray(CustomSkip.self, forKey: .customSkips)
        customSkipTombstones = c.lossyDictionary(Date.self, forKey: .customSkipTombstones)
        introLengths = c.lossyArray(IntroLength.self, forKey: .introLengths)
        introLengthTombstones = c.lossyDictionary(Date.self, forKey: .introLengthTombstones)
    }
}

/// What one device writes to `.aniworld-sync/devices/<deviceID>.json`.
struct SyncSnapshot: Codable, Sendable {
    /// Stays 1: the statistics fields below are optional additions. Older app versions simply ignore
    /// them (and omit them when writing their own file), newer ones fall back to empty values.
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var deviceID: String
    var deviceName: String
    var writtenAt: Date
    var favorites: [FavoriteEntry]
    var favoriteTombstones: [String: Date]
    var history: [WatchEntry]
    var historyTombstones: [String: Date]
    var historyClearedAt: Date?
    var progress: [String: EpisodeProgress]
    var languages: [String: LanguageChoice]
    var resetAt: Date?
    var customSkips: [CustomSkip]
    var customSkipTombstones: [String: Date]
    /// Optional addition: own intro lengths per episode or series.
    var introLengths: [IntroLength]
    var introLengthTombstones: [String: Date]
    /// Watch sessions recorded on *this* device only (each device writes its own; merge = union).
    var statsSessions: [WatchSession]
    var statsSeriesMeta: [String: SeriesMeta]
    var statsResetAt: Date?
    /// Optional addition: this device kept its own statistics against a newer reset (see `StatsState`).
    var statsRestoredAt: Date?
    /// Optional addition: download data volume per day recorded on this device.
    var statsDataUsage: [DataUsageEntry]
    /// Optional addition since 0.6.1: app settings by key (see `SettingsMerge`). Not part of `LibraryState`,
    /// so "alles zurücksetzen" and backups leave them alone.
    var settings: [String: SettingEntry]

    init(deviceID: String, deviceName: String, writtenAt: Date = Date(), state: LibraryState,
         stats: StatsState = StatsState(), settings: [String: SettingEntry] = [:]) {
        schemaVersion = Self.currentSchemaVersion
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.writtenAt = writtenAt
        favorites = state.favorites
        favoriteTombstones = state.favoriteTombstones
        history = state.history
        historyTombstones = state.historyTombstones
        historyClearedAt = state.historyClearedAt
        progress = state.progress
        languages = state.languages
        resetAt = state.resetAt
        customSkips = state.customSkips
        customSkipTombstones = state.customSkipTombstones
        introLengths = state.introLengths
        introLengthTombstones = state.introLengthTombstones
        statsSessions = stats.sessions
        statsSeriesMeta = stats.seriesMeta
        statsResetAt = stats.resetAt
        statsRestoredAt = stats.restoredAt
        statsDataUsage = stats.dataUsage
        self.settings = settings
    }

    var statsState: StatsState {
        StatsState(sessions: statsSessions, seriesMeta: statsSeriesMeta, resetAt: statsResetAt,
                   dataUsage: statsDataUsage, restoredAt: statsRestoredAt)
    }

    var state: LibraryState {
        LibraryState(favorites: favorites, favoriteTombstones: favoriteTombstones,
                     history: history, historyTombstones: historyTombstones,
                     historyClearedAt: historyClearedAt, progress: progress,
                     languages: languages, resetAt: resetAt,
                     customSkips: customSkips, customSkipTombstones: customSkipTombstones,
                     introLengths: introLengths, introLengthTombstones: introLengthTombstones)
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, deviceID, deviceName, writtenAt, favorites, favoriteTombstones
        case history, historyTombstones, historyClearedAt, progress, languages, resetAt
        case customSkips, customSkipTombstones, introLengths, introLengthTombstones
        case statsSessions, statsSeriesMeta, statsResetAt, statsRestoredAt, statsDataUsage
        case settings
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        deviceID = try c.decode(String.self, forKey: .deviceID)
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? ""
        writtenAt = try c.decodeIfPresent(Date.self, forKey: .writtenAt) ?? .distantPast
        favorites = try c.decodeIfPresent([FavoriteEntry].self, forKey: .favorites) ?? []
        favoriteTombstones = try c.decodeIfPresent([String: Date].self, forKey: .favoriteTombstones) ?? [:]
        history = try c.decodeIfPresent([WatchEntry].self, forKey: .history) ?? []
        historyTombstones = try c.decodeIfPresent([String: Date].self, forKey: .historyTombstones) ?? [:]
        historyClearedAt = try c.decodeIfPresent(Date.self, forKey: .historyClearedAt)
        progress = try c.decodeIfPresent([String: EpisodeProgress].self, forKey: .progress) ?? [:]
        languages = try c.decodeIfPresent([String: LanguageChoice].self, forKey: .languages) ?? [:]
        resetAt = try c.decodeIfPresent(Date.self, forKey: .resetAt)
        customSkips = try c.decodeIfPresent([CustomSkip].self, forKey: .customSkips) ?? []
        customSkipTombstones = try c.decodeIfPresent([String: Date].self, forKey: .customSkipTombstones) ?? [:]
        introLengths = c.lossyArray(IntroLength.self, forKey: .introLengths)
        introLengthTombstones = c.lossyDictionary(Date.self, forKey: .introLengthTombstones)
        statsSessions = try c.decodeIfPresent([WatchSession].self, forKey: .statsSessions) ?? []
        statsSeriesMeta = try c.decodeIfPresent([String: SeriesMeta].self, forKey: .statsSeriesMeta) ?? [:]
        statsResetAt = try c.decodeIfPresent(Date.self, forKey: .statsResetAt)
        statsRestoredAt = try c.decodeIfPresent(Date.self, forKey: .statsRestoredAt)
        statsDataUsage = try c.decodeIfPresent([DataUsageEntry].self, forKey: .statsDataUsage) ?? []
        settings = c.lossyDictionary(SettingEntry.self, forKey: .settings)
    }
}
