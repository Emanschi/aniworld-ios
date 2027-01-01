import Foundation
import Observation
import AniworldKit

/// User settings, persisted in UserDefaults. Owned by Agent C.
@MainActor
@Observable
final class SettingsStore {
    var languagePriority: [StreamLanguage] = StreamPreferences.default.languagePriority {
        didSet {
            let normalized = Self.normalize(languagePriority)
            // Assigning inside didSet does not re-run it, so persist the normalized list here.
            if normalized != languagePriority { languagePriority = normalized }
            defaults.set(normalized.map(\.rawValue), forKey: Keys.languagePriority)
        }
    }
    var hosterPriority: [String] = StreamPreferences.default.hosterPriority {
        didSet { defaults.set(hosterPriority, forKey: Keys.hosterPriority) }
    }
    /// Play the next episode automatically when one ends.
    var autoplayNext: Bool = true {
        didSet { defaults.set(autoplayNext, forKey: Keys.autoplayNext) }
    }
    /// Countdown before autoplay, seconds.
    var autoplayCountdown: Int = 8 {
        didSet { defaults.set(autoplayCountdown, forKey: Keys.autoplayCountdown) }
    }
    /// First choice of the sleep timer in the player, in minutes; 0 = after the episode. It never starts by itself.
    var sleepTimerMinutes: Int = 30 {
        didSet { defaults.set(sleepTimerMinutes, forKey: Keys.sleepTimerMinutes) }
    }
    /// App id of the own Chromecast receiver (see `receiver/`); empty = Google's standard player.
    var castReceiverAppID: String = "" {
        didSet { defaults.set(castReceiverAppID, forKey: Keys.castReceiverAppID) }
    }
    /// Shows "Intro überspringen" in the player.
    var enableSkipDetection: Bool = true {
        didSet { defaults.set(enableSkipDetection, forKey: Keys.enableSkipDetection) }
    }
    /// Automatically skip opening when timestamps are detected.
    var autoSkipIntro: Bool = false {
        didSet { defaults.set(autoSkipIntro, forKey: Keys.autoSkipIntro) }
    }
    /// Check that a stream's segments load before playing (slower, more reliable).
    var verifyStreams: Bool = true {
        didSet { defaults.set(verifyStreams, forKey: Keys.verifyStreams) }
    }
    /// Lokale Mitteilung bei neuen Folgen der Favoriten.
    var notifyNewEpisodes: Bool = false {
        didSet { defaults.set(notifyNewEpisodes, forKey: Keys.notifyNewEpisodes) }
    }
    /// Mitteilung bei neuer App-Version.
    var notifyAppUpdates: Bool = true {
        didSet { defaults.set(notifyAppUpdates, forKey: Keys.notifyAppUpdates) }
    }
    /// Tägliche Erinnerung, solange heute noch keine ganze Folge geschaut wurde.
    var streakReminders: Bool = false {
        didSet { defaults.set(streakReminders, forKey: Keys.streakReminders) }
    }
    /// Uhrzeit der Streak-Erinnerung in Minuten ab Mitternacht.
    var streakReminderMinutes: Int = 19 * 60 {
        didSet { defaults.set(streakReminderMinutes, forKey: Keys.streakReminderMinutes) }
    }
    /// Ankündigungen des Entwicklers auch als Mitteilung, wenn die App im Hintergrund prüft.
    var notifyAnnouncements: Bool = true {
        didSet { defaults.set(notifyAnnouncements, forKey: Keys.notifyAnnouncements) }
    }
    /// Erinnerung, bevor die per Sideload installierte App abläuft.
    var sideloadReminder: Bool = false {
        didSet { defaults.set(sideloadReminder, forKey: Keys.sideloadReminder) }
    }
    /// Wie viele Tage vorher erinnert wird (1...7).
    var sideloadReminderDays: Int = 1 {
        didSet { defaults.set(sideloadReminderDays, forKey: Keys.sideloadReminderDays) }
    }
    /// Komprimierung heruntergeladener MP4-Folgen (Neukodierung auf dem Gerät).
    var compressDownloads: Bool = true {
        didSet { defaults.set(compressDownloads, forKey: Keys.compressDownloads) }
    }
    /// Zielauflösung / Kompressionsstufe für Downloads.
    var downloadQuality: DownloadQuality = .medium {
        didSet { defaults.set(downloadQuality.rawValue, forKey: Keys.downloadQuality) }
    }
    /// Gesehene Folgen nach dem Anschauen automatisch aus den Downloads löschen.
    var autoDeleteWatchedDownloads: Bool = false {
        didSet {
            defaults.set(autoDeleteWatchedDownloads, forKey: Keys.autoDeleteWatchedDownloads)
        }
    }
    /// Nachschub für heruntergeladene Serien: pro Serie fragen, immer oder nie.
    var refillMode: RefillMode = .ask {
        didSet { defaults.set(refillMode.rawValue, forKey: Keys.refillMode) }
    }
    /// So viele ungesehene Folgen hält das Nachladen bereit.
    var refillCount: Int = 3 {
        didSet { defaults.set(refillCount, forKey: Keys.refillCount) }
    }
    /// Downloads nur im WLAN durchführen, um mobiles Datenvolumen zu schonen.
    var downloadOnlyOnWiFi: Bool = true {
        didSet {
            defaults.set(downloadOnlyOnWiFi, forKey: Keys.downloadOnlyOnWiFi)
            NotificationCenter.default.post(name: .downloadNetworkPolicyChanged, object: nil)
        }
    }

    /// Maximale Streaming-Qualität im WLAN / LAN.
    var streamQualityWiFi: StreamQuality = .auto {
        didSet { defaults.set(streamQualityWiFi.rawValue, forKey: Keys.streamQualityWiFi) }
    }
    /// Maximale Streaming-Qualität über mobile Daten.
    var streamQualityCellular: StreamQuality = .medium {
        didSet { defaults.set(streamQualityCellular.rawValue, forKey: Keys.streamQualityCellular) }
    }
    /// Beim Streamen über mobile Daten einmal pro App-Start auf den Datenverbrauch hinweisen.
    var warnOnCellularStreaming: Bool = true {
        didSet { defaults.set(warnOnCellularStreaming, forKey: Keys.warnOnCellularStreaming) }
    }

    var streamPreferences: StreamPreferences {
        StreamPreferences(languagePriority: languagePriority, hosterPriority: hosterPriority)
    }

    @ObservationIgnored private let defaults: UserDefaults

    private enum Keys {
        static let languagePriority = "settings.languagePriority"
        static let hosterPriority = "settings.hosterPriority"
        static let autoplayNext = "settings.autoplayNext"
        static let autoplayCountdown = "settings.autoplayCountdown"
        static let sleepTimerMinutes = "settings.sleepTimerMinutes"
        static let castReceiverAppID = "settings.castReceiverAppID"
        static let enableSkipDetection = "settings.enableSkipDetection"
        static let autoSkipIntro = "settings.autoSkipIntro"
        static let verifyStreams = "settings.verifyStreams"
        static let notifyNewEpisodes = "settings.notifyNewEpisodes"
        static let notifyAppUpdates = "settings.notifyAppUpdates"
        static let notifyAnnouncements = "settings.notifyAnnouncements"
        static let sideloadReminder = "settings.sideloadReminder"
        static let sideloadReminderDays = "settings.sideloadReminderDays"
        static let streakReminders = "settings.streakReminders"
        static let streakReminderMinutes = "settings.streakReminderMinutes"
        static let compressDownloads = "settings.compressDownloads"
        static let downloadQuality = "settings.downloadQuality"
        static let autoDeleteWatchedDownloads = "settings.autoDeleteWatchedDownloads"
        static let refillMode = "settings.refillMode"
        static let refillCount = "settings.refillCount"
        static let downloadOnlyOnWiFi = "settings.downloadOnlyOnWiFi"
        static let streamQualityWiFi = "settings.streamQualityWiFi"
        static let streamQualityCellular = "settings.streamQualityCellular"
        static let warnOnCellularStreaming = "settings.warnOnCellularStreaming"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    /// Reads all stored values. Also called after sync wrote values of another device; only real changes are
    /// assigned, so views and `didSet` don't react to the rest.
    func load() {
        func assign<T: Equatable>(_ path: ReferenceWritableKeyPath<SettingsStore, T>, _ value: T?) {
            if let value, self[keyPath: path] != value { self[keyPath: path] = value }
        }
        func bool(_ key: String) -> Bool? {
            defaults.object(forKey: key) == nil ? nil : defaults.bool(forKey: key)
        }
        func int(_ key: String, _ range: ClosedRange<Int>) -> Int? {
            defaults.object(forKey: key) == nil
                ? nil : min(max(defaults.integer(forKey: key), range.lowerBound), range.upperBound)
        }
        func choice<T: RawRepresentable>(_ key: String) -> T? where T.RawValue == String {
            defaults.string(forKey: key).flatMap { T(rawValue: $0) }
        }

        if let raw = defaults.array(forKey: Keys.languagePriority) as? [String] {
            assign(\.languagePriority, Self.normalize(raw.compactMap { StreamLanguage(rawValue: $0) }))
        }
        if let hosters = defaults.array(forKey: Keys.hosterPriority) as? [String], !hosters.isEmpty {
            assign(\.hosterPriority, hosters)
        }
        assign(\.autoplayNext, bool(Keys.autoplayNext))
        assign(\.autoplayCountdown, int(Keys.autoplayCountdown, 1...60))
        assign(\.sleepTimerMinutes, int(Keys.sleepTimerMinutes, 0...180))
        assign(\.castReceiverAppID, defaults.string(forKey: Keys.castReceiverAppID))
        assign(\.enableSkipDetection, bool(Keys.enableSkipDetection))
        assign(\.autoSkipIntro, bool(Keys.autoSkipIntro))
        assign(\.verifyStreams, bool(Keys.verifyStreams))
        assign(\.notifyNewEpisodes, bool(Keys.notifyNewEpisodes))
        assign(\.notifyAppUpdates, bool(Keys.notifyAppUpdates))
        assign(\.notifyAnnouncements, bool(Keys.notifyAnnouncements))
        assign(\.streakReminders, bool(Keys.streakReminders))
        assign(\.streakReminderMinutes, int(Keys.streakReminderMinutes, 0...(24 * 60 - 1)))
        assign(\.sideloadReminder, bool(Keys.sideloadReminder))
        assign(\.sideloadReminderDays, int(Keys.sideloadReminderDays, 1...7))
        assign(\.compressDownloads, bool(Keys.compressDownloads))
        assign(\.downloadQuality, choice(Keys.downloadQuality))
        assign(\.autoDeleteWatchedDownloads, bool(Keys.autoDeleteWatchedDownloads))
        assign(\.refillMode, choice(Keys.refillMode))
        assign(\.refillCount, int(Keys.refillCount, 1...10))
        assign(\.downloadOnlyOnWiFi, bool(Keys.downloadOnlyOnWiFi))
        assign(\.streamQualityWiFi, choice(Keys.streamQualityWiFi))
        assign(\.streamQualityCellular, choice(Keys.streamQualityCellular))
        assign(\.warnOnCellularStreaming, bool(Keys.warnOnCellularStreaming))
    }

    /// Everything that is synced. New settings must be added here.
    static let synced: [SyncedSetting] = [
        .init(Keys.languagePriority, .list(StreamLanguage.allCases.map(\.rawValue))),
        .init(Keys.hosterPriority, .list(nil)),
        .init(Keys.autoplayNext, .bool),
        .init(Keys.autoplayCountdown, .int(1...60)),
        .init(Keys.sleepTimerMinutes, .int(0...180)),
        .init(Keys.castReceiverAppID, .text(nil)),
        .init(Keys.enableSkipDetection, .bool),
        .init(Keys.autoSkipIntro, .bool),
        .init(Keys.verifyStreams, .bool),
        .init(Keys.notifyNewEpisodes, .bool),
        .init(Keys.notifyAppUpdates, .bool),
        .init(Keys.notifyAnnouncements, .bool),
        .init(Keys.streakReminders, .bool),
        .init(Keys.streakReminderMinutes, .int(0...(24 * 60 - 1))),
        .init(Keys.sideloadReminder, .bool),
        .init(Keys.sideloadReminderDays, .int(1...7)),
        .init(Keys.compressDownloads, .bool),
        .init(Keys.downloadQuality, .text(DownloadQuality.allCases.map(\.rawValue))),
        .init(Keys.autoDeleteWatchedDownloads, .bool),
        .init(Keys.refillMode, .text(RefillMode.allCases.map(\.rawValue))),
        .init(Keys.refillCount, .int(1...10)),
        .init(Keys.downloadOnlyOnWiFi, .bool),
        .init(Keys.streamQualityWiFi, .text(StreamQuality.allCases.map(\.rawValue))),
        .init(Keys.streamQualityCellular, .text(StreamQuality.allCases.map(\.rawValue))),
        .init(Keys.warnOnCellularStreaming, .bool),
        // Choices the views remember themselves (`@AppStorage`).
        .init("favoritesSort", .text(FavoritesSort.allCases.map(\.rawValue))),
        .init("calendarOnlyMine", .bool),
        .init("downloads.loadWatchedToo", .bool),
        .init("downloads.deleteWatchedOnly", .bool),
    ]

    /// Removes duplicates and appends missing languages so all three are always present.
    private static func normalize(_ list: [StreamLanguage]) -> [StreamLanguage] {
        var seen = Set<StreamLanguage>()
        var result = list.filter { seen.insert($0).inserted }
        for lang in StreamLanguage.allCases where !seen.contains(lang) {
            result.append(lang)
        }
        return result
    }
}

/// When finished episodes are replaced by the next ones ("Automatisch nachladen").
enum RefillMode: String, CaseIterable, Identifiable {
    case ask, always, off

    var id: String { rawValue }
    var title: String {
        switch self {
        case .ask: "Pro Serie fragen"
        case .always: "Immer"
        case .off: "Aus"
        }
    }
}

extension Notification.Name {
    /// Posted when "Nur im WLAN herunterladen" changes, so running downloads can react immediately.
    static let downloadNetworkPolicyChanged = Notification.Name("aniworld.downloadNetworkPolicyChanged")
}
