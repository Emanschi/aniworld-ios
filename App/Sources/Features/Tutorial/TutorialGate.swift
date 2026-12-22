import Foundation

/// One exercise of the tutorial. `revision` says with which update it came: everybody does the whole tutorial
/// once, later updates only show the exercises that are new since then.
enum TutorialStep: Int, CaseIterable, Identifiable {
    case favorite, download, refill, play, intro

    var id: Int { rawValue }

    /// New exercise for a new feature: add a case with the next higher number.
    var revision: Int {
        switch self {
        case .favorite, .download, .refill, .play, .intro: 1
        }
    }

    /// Happens inside the practice player instead of on the series page.
    var isInPlayer: Bool { self == .intro }
}

/// Remembers which exercises were already done (or skipped).
enum TutorialGate {
    static let seenKey = "tutorial.seenRevision"
    /// Set by "Tutorial ansehen" in the settings: shows everything again.
    static let replayKey = "tutorial.replay"

    static func pendingSteps(defaults: UserDefaults = .standard) -> [TutorialStep] {
        if defaults.bool(forKey: replayKey) { return TutorialStep.allCases }
        let seen = defaults.integer(forKey: seenKey)
        return TutorialStep.allCases.filter { $0.revision > seen }
    }

    /// First time (or replay) with welcome text; after an update only "Neu in AniWorld".
    static func isFirstTime(defaults: UserDefaults = .standard) -> Bool {
        defaults.integer(forKey: seenKey) == 0 || defaults.bool(forKey: replayKey)
    }

    static func finish(defaults: UserDefaults = .standard) {
        defaults.set(TutorialStep.allCases.map(\.revision).max() ?? 0, forKey: seenKey)
        defaults.set(false, forKey: replayKey)
    }
}
