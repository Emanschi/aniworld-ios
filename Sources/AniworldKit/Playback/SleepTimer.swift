import Foundation

/// Stops the playback after a while. Only time that really plays counts, so a pause holds the timer and an old
/// one never stops an episode started the next day.
public struct SleepTimer: Equatable, Sendable {
    public enum Mode: Hashable, Sendable {
        case endOfEpisode
        case minutes(Int)
    }

    public static let choices: [Mode] = [.endOfEpisode, .minutes(15), .minutes(30), .minutes(45), .minutes(60)]
    /// The sound fades out over the last seconds.
    static let fade: TimeInterval = 8
    /// Ticks come twice a second; a longer gap was no playback (loading, app suspended).
    static let maxStep: TimeInterval = 3

    public let mode: Mode
    /// Seconds left to play, nil for `endOfEpisode`.
    public private(set) var remaining: TimeInterval?
    private var lastTick: TimeInterval?

    public init(_ mode: Mode) {
        self.mode = mode
        if case .minutes(let minutes) = mode { remaining = TimeInterval(minutes) * 60 }
    }

    /// - Parameter uptime: a clock that only goes forward, in seconds.
    /// - Returns: true when the time is up.
    public mutating func tick(isPlaying: Bool, uptime: TimeInterval) -> Bool {
        defer { lastTick = isPlaying ? uptime : nil }
        guard isPlaying, let left = remaining, let last = lastTick else { return false }
        let step = uptime - last
        if step > 0, step <= Self.maxStep { remaining = max(0, left - step) }
        return remaining == 0
    }

    public var volume: Float {
        guard let remaining, remaining < Self.fade else { return 1 }
        return Float(remaining / Self.fade)
    }

    /// For the button: "24 Min." or "Folge".
    public var shortText: String {
        remaining.map { "\(max(1, Int(($0 / 60).rounded(.up)))) Min." } ?? "Folge"
    }
}
