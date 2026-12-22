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
    /// Length of the "Intro überspringen" jump, seconds.
    var introSkipSeconds: Int = 85 {
        didSet { defaults.set(introSkipSeconds, forKey: Keys.introSkipSeconds) }
    }
    /// App id of the own Chromecast receiver (see `receiver/`); empty = Google's standard player.
    var castReceiverAppID: String = "" {
        didSet { defaults.set(castReceiverAppID, forKey: Keys.castReceiverAppID) }
    }
    /// Automatic detection of intro/outro timestamps.
    var enableSkipDetection: Bool = true {
        didSet { defaults.set(enableSkipDetection, forKey: Keys.enableSkipDetection) }
    }
    /// Automatically skip opening when timestamps are detected.
    var autoSkipIntro: Bool = false {
        didSet { defaults.set(autoSkipIntro, forKey: Keys.autoSkipIntro) }
    }
    /// Automatically skip ending when timestamps are detected.
    var autoSkipEnding: Bool = false {
        didSet { defaults.set(autoSkipEnding, forKey: Keys.autoSkipEnding) }
    }
    /// With autoplay on: when the outro starts, skip it and start the next episode (via the countdown).
    var autoNextOnOutro: Bool = false {
        didSet { defaults.set(autoNextOnOutro, forKey: Keys.autoNextOnOutro) }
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
        static let introSkipSeconds = "settings.introSkipSeconds"
        static let castReceiverAppID = "settings.castReceiverAppID"
        static let enableSkipDetection = "settings.enableSkipDetection"
        static let autoSkipIntro = "settings.autoSkipIntro"
        static let autoSkipEnding = "settings.autoSkipEnding"
        static let autoNextOnOutro = "settings.autoNextOnOutro"
        static let verifyStreams = "settings.verifyStreams"
        static let notifyNewEpisodes = "settings.notifyNewEpisodes"
        static let notifyAppUpdates = "settings.notifyAppUpdates"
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
        // Assigning inside init does not trigger didSet.
        if let raw = defaults.array(forKey: Keys.languagePriority) as? [String] {
            languagePriority = Self.normalize(raw.compactMap { StreamLanguage(rawValue: $0) })
        }
        if let hosters = defaults.array(forKey: Keys.hosterPriority) as? [String], !hosters.isEmpty {
            hosterPriority = hosters
        }
        if defaults.object(forKey: Keys.autoplayNext) != nil {
            autoplayNext = defaults.bool(forKey: Keys.autoplayNext)
        }
        if defaults.object(forKey: Keys.autoplayCountdown) != nil {
            autoplayCountdown = max(defaults.integer(forKey: Keys.autoplayCountdown), 1)
        }
        if defaults.object(forKey: Keys.introSkipSeconds) != nil {
            introSkipSeconds = max(defaults.integer(forKey: Keys.introSkipSeconds), 1)
        }
        if let appID = defaults.string(forKey: Keys.castReceiverAppID) {
            castReceiverAppID = appID
        }
        if defaults.object(forKey: Keys.enableSkipDetection) != nil {
            enableSkipDetection = defaults.bool(forKey: Keys.enableSkipDetection)
        }
        if defaults.object(forKey: Keys.autoSkipIntro) != nil {
            autoSkipIntro = defaults.bool(forKey: Keys.autoSkipIntro)
        }
        if defaults.object(forKey: Keys.autoSkipEnding) != nil {
            autoSkipEnding = defaults.bool(forKey: Keys.autoSkipEnding)
        }
        if defaults.object(forKey: Keys.autoNextOnOutro) != nil {
            autoNextOnOutro = defaults.bool(forKey: Keys.autoNextOnOutro)
        }
        if defaults.object(forKey: Keys.verifyStreams) != nil {
            verifyStreams = defaults.bool(forKey: Keys.verifyStreams)
        }
        if defaults.object(forKey: Keys.notifyNewEpisodes) != nil {
            notifyNewEpisodes = defaults.bool(forKey: Keys.notifyNewEpisodes)
        }
        if defaults.object(forKey: Keys.notifyAppUpdates) != nil {
            notifyAppUpdates = defaults.bool(forKey: Keys.notifyAppUpdates)
        }
        if defaults.object(forKey: Keys.streakReminders) != nil {
            streakReminders = defaults.bool(forKey: Keys.streakReminders)
        }
        if defaults.object(forKey: Keys.streakReminderMinutes) != nil {
            streakReminderMinutes = min(max(defaults.integer(forKey: Keys.streakReminderMinutes), 0), 24 * 60 - 1)
        }
        sideloadReminder = defaults.bool(forKey: Keys.sideloadReminder)
        if defaults.object(forKey: Keys.sideloadReminderDays) != nil {
            sideloadReminderDays = min(max(defaults.integer(forKey: Keys.sideloadReminderDays), 1), 7)
        }
        if defaults.object(forKey: Keys.compressDownloads) != nil {
            compressDownloads = defaults.bool(forKey: Keys.compressDownloads)
        }
        if let rawQuality = defaults.string(forKey: Keys.downloadQuality),
           let quality = DownloadQuality(rawValue: rawQuality) {
            downloadQuality = quality
        }
        if defaults.object(forKey: Keys.autoDeleteWatchedDownloads) != nil {
            autoDeleteWatchedDownloads = defaults.bool(forKey: Keys.autoDeleteWatchedDownloads)
        }
        if let raw = defaults.string(forKey: Keys.refillMode), let value = RefillMode(rawValue: raw) {
            refillMode = value
        }
        if defaults.object(forKey: Keys.refillCount) != nil {
            refillCount = min(max(defaults.integer(forKey: Keys.refillCount), 1), 10)
        }
        if defaults.object(forKey: Keys.downloadOnlyOnWiFi) != nil {
            downloadOnlyOnWiFi = defaults.bool(forKey: Keys.downloadOnlyOnWiFi)
        }
        if let raw = defaults.string(forKey: Keys.streamQualityWiFi), let value = StreamQuality(rawValue: raw) {
            streamQualityWiFi = value
        }
        if let raw = defaults.string(forKey: Keys.streamQualityCellular), let value = StreamQuality(rawValue: raw) {
            streamQualityCellular = value
        }
        if defaults.object(forKey: Keys.warnOnCellularStreaming) != nil {
            warnOnCellularStreaming = defaults.bool(forKey: Keys.warnOnCellularStreaming)
        }
    }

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
