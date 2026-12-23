import Foundation
import AniworldKit

/// Contents of `library.json`. Every entry is decoded on its own: an unreadable one is skipped instead
/// of dropping favorites, history and progress altogether.
struct LibraryFile: Codable, LossReporting {
    var favorites: [FavoriteEntry] = []
    var history: [WatchEntry] = []
    var progress: [String: EpisodeProgress] = [:]
    var languages: [String: StreamLanguage] = [:]
    var languageTimes: [String: Date] = [:]
    var favoriteTombstones: [String: Date] = [:]
    var historyTombstones: [String: Date] = [:]
    var historyClearedAt: Date?
    var resetAt: Date?
    var customSkips: [CustomSkip] = []
    var customSkipTombstones: [String: Date] = [:]
    var introLengths: [IntroLength] = []
    var introLengthTombstones: [String: Date] = [:]
    var mutedSkipPromptSlugs: [String] = []

    init() {}

    enum CodingKeys: String, CodingKey {
        case favorites, history, progress, languages
        case languageTimes, favoriteTombstones, historyTombstones, historyClearedAt, resetAt
        case customSkips, customSkipTombstones, introLengths, introLengthTombstones, mutedSkipPromptSlugs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        favorites = c.lossyArray(FavoriteEntry.self, forKey: .favorites)
        history = c.lossyArray(WatchEntry.self, forKey: .history)
        progress = c.lossyDictionary(EpisodeProgress.self, forKey: .progress)
        languages = c.lossyDictionary(StreamLanguage.self, forKey: .languages)
        languageTimes = c.lossyDictionary(Date.self, forKey: .languageTimes)
        favoriteTombstones = c.lossyDictionary(Date.self, forKey: .favoriteTombstones)
        historyTombstones = c.lossyDictionary(Date.self, forKey: .historyTombstones)
        historyClearedAt = c.lossyValue(Date.self, forKey: .historyClearedAt)
        resetAt = c.lossyValue(Date.self, forKey: .resetAt)
        customSkips = c.lossyArray(CustomSkip.self, forKey: .customSkips)
        customSkipTombstones = c.lossyDictionary(Date.self, forKey: .customSkipTombstones)
        introLengths = c.lossyArray(IntroLength.self, forKey: .introLengths)
        introLengthTombstones = c.lossyDictionary(Date.self, forKey: .introLengthTombstones)
        mutedSkipPromptSlugs = c.lossyArray(String.self, forKey: .mutedSkipPromptSlugs)
    }

    var entryCounts: [String: Int] {
        ["favorites": favorites.count, "history": history.count, "progress": progress.count,
         "languages": languages.count, "customSkips": customSkips.count, "introLengths": introLengths.count]
    }
}
