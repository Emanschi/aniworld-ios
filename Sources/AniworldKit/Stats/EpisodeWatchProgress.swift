import Foundation

/// How much of an episode was really played, so that jumping to the end does not count as watched
/// (streak, statistics). Counts every part once: watching the same minute again adds nothing.
public struct EpisodeWatchProgress: Sendable {
    /// The position has to get this far ...
    public static let completedFraction = 0.9
    /// ... and this much of the episode (without skipped intros) must have been played. Leaves room for
    /// jumping over the recap or a few scenes.
    public static let requiredShare = 0.7
    /// Skipped intros reduce what has to be played by at most this much.
    static let maxSkippedCredit: Double = 5 * 60

    /// Highest position reached, as a fraction of the duration.
    public private(set) var maxFraction: Double = 0
    public private(set) var duration: Double = 0
    /// Seconds played in earlier sessions (e.g. the first half yesterday).
    private let earlierSeconds: Double
    private var skippedSeconds: Double = 0
    private var reachedEnd = false
    /// Played parts, sorted, not overlapping.
    private var parts: [ClosedRange<Double>] = []
    private var lastPosition: Double?

    public init(earlierSeconds: Double = 0) {
        self.earlierSeconds = max(earlierSeconds, 0)
    }

    /// Seconds of the episode played since it was opened, every part once.
    public var playedSeconds: Double { parts.reduce(0) { $0 + $1.upperBound - $1.lowerBound } }

    public var isCompleted: Bool {
        guard duration > 0, reachedEnd || maxFraction >= Self.completedFraction else { return false }
        let needed = (duration - min(skippedSeconds, Self.maxSkippedCredit)) * Self.requiredShare
        return playedSeconds + earlierSeconds >= needed
    }

    /// - Parameters:
    ///   - elapsed: real seconds since the previous tick, 0 when unknown.
    ///   - tolerance: how far the position may run ahead of the clock before it counts as a jump.
    public mutating func tick(position: Double, duration: Double, elapsed: Double, rate: Double,
                              isPlaying: Bool, tolerance: Double = 1) {
        guard position.isFinite, position >= 0 else { return }
        defer { lastPosition = position }
        if duration.isFinite, duration > 0 {
            self.duration = duration
            maxFraction = max(maxFraction, min(position / duration, 1))
        }
        guard isPlaying, elapsed > 0, let last = lastPosition, position > last,
              position - last <= elapsed * max(rate, 1) + tolerance else { return }
        add(last...position)
    }

    public mutating func noteSkipped(seconds: Double) {
        if seconds > 0 { skippedSeconds += seconds }
    }

    /// The player ran to the end.
    public mutating func markEnded() { reachedEnd = true }

    private mutating func add(_ part: ClosedRange<Double>) {
        var merged = part
        var rest: [ClosedRange<Double>] = []
        for p in parts {
            if p.overlaps(merged) {
                merged = min(p.lowerBound, merged.lowerBound)...max(p.upperBound, merged.upperBound)
            } else {
                rest.append(p)
            }
        }
        rest.append(merged)
        parts = rest.sorted { $0.lowerBound < $1.lowerBound }
    }

    /// Seconds of this episode played before now and not yet part of a completed viewing. Sessions older than
    /// 30 days no longer count.
    public static func earlierSeconds(in sessions: [WatchSession], slug: String, season: Int, episode: Int,
                                      now: Date = Date()) -> Double {
        let own = sessions.filter { $0.seriesSlug == slug && $0.season == season && $0.episode == episode
            && now.timeIntervalSince($0.endedAt) < 30 * 86_400 }
        let lastCompleted = own.filter(\.completed).map(\.endedAt).max()
        return own.filter { !$0.completed && $0.endedAt > (lastCompleted ?? .distantPast) }
            .reduce(0) { $0 + $1.watchedSeconds * max($1.playbackRate, 0) }
    }
}
