import XCTest
@testable import AniworldKit

final class EpisodeWatchProgressTests: XCTestCase {
    private let duration: Double = 1400

    /// Plays from `start` to `end` in half-second ticks.
    private func play(_ p: inout EpisodeWatchProgress, _ start: Double, _ end: Double, rate: Double = 1) {
        p.tick(position: start, duration: duration, elapsed: 0, rate: rate, isPlaying: true)
        var pos = start
        while pos < end {
            pos = min(pos + 0.5 * rate, end)
            p.tick(position: pos, duration: duration, elapsed: 0.5, rate: rate, isPlaying: true)
        }
    }

    func testJumpingToTheEndDoesNotCount() {
        var p = EpisodeWatchProgress()
        play(&p, 0, 40)
        play(&p, 1300, 1400)
        p.markEnded()
        XCTAssertFalse(p.isCompleted)
        XCTAssertEqual(p.playedSeconds, 140, accuracy: 1)
    }

    func testWatchingCounts() {
        var p = EpisodeWatchProgress()
        play(&p, 0, 1200)
        XCTAssertFalse(p.isCompleted, "not at the end yet")
        play(&p, 1200, 1265)
        XCTAssertTrue(p.isCompleted)

        var fast = EpisodeWatchProgress()
        play(&fast, 0, 1300, rate: 2)
        XCTAssertTrue(fast.isCompleted, "double speed is still the whole episode")
    }

    func testSkippedIntroAndSmallJumps() {
        var p = EpisodeWatchProgress()
        play(&p, 0, 60)
        p.noteSkipped(seconds: 90)
        play(&p, 150, 700)
        play(&p, 900, 1300)
        XCTAssertTrue(p.isCompleted)
    }

    func testRepeatingAPartCountsOnce() {
        var p = EpisodeWatchProgress()
        for _ in 0..<10 { play(&p, 0, 120) }
        play(&p, 1300, 1400)
        XCTAssertEqual(p.playedSeconds, 220, accuracy: 1)
        XCTAssertFalse(p.isCompleted)
    }

    /// The TV goes on while iOS suspends the app: the position moved with the clock.
    func testCastGap() {
        var p = EpisodeWatchProgress()
        p.tick(position: 10, duration: duration, elapsed: 0, rate: 1, isPlaying: true, tolerance: 3)
        p.tick(position: 1300, duration: duration, elapsed: 1291, rate: 1, isPlaying: true, tolerance: 3)
        XCTAssertTrue(p.isCompleted)
        var jumped = EpisodeWatchProgress()
        jumped.tick(position: 10, duration: duration, elapsed: 0, rate: 1, isPlaying: true, tolerance: 3)
        jumped.tick(position: 1300, duration: duration, elapsed: 30, rate: 1, isPlaying: true, tolerance: 3)
        XCTAssertFalse(jumped.isCompleted)
    }

    func testFirstHalfYesterday() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func session(_ id: String, daysAgo: Double, seconds: Double, completed: Bool = false, ep: Int = 1) -> WatchSession {
            let end = now.addingTimeInterval(-daysAgo * 86_400)
            return WatchSession(id: id, seriesSlug: "a", seriesTitle: "A", season: 1, episode: ep, language: nil,
                                hoster: "VOE", startedAt: end.addingTimeInterval(-seconds), endedAt: end,
                                watchedSeconds: seconds, episodeDuration: duration, completed: completed,
                                skippedSeconds: 0, wasOffline: false, deviceID: "d")
        }
        func earlier(_ s: [WatchSession]) -> Double {
            EpisodeWatchProgress.earlierSeconds(in: s, slug: "a", season: 1, episode: 1, now: now)
        }
        let half = session("1", daysAgo: 1, seconds: 700)
        XCTAssertEqual(earlier([half, session("2", daysAgo: 1, seconds: 500, ep: 2)]), 700)
        XCTAssertEqual(earlier([half, session("3", daysAgo: 0.5, seconds: 700, completed: true)]), 0,
                       "belongs to a viewing that is already done")
        XCTAssertEqual(earlier([session("4", daysAgo: 40, seconds: 700)]), 0)
        var p = EpisodeWatchProgress(earlierSeconds: 700)
        play(&p, 700, 1300)
        XCTAssertTrue(p.isCompleted)
    }
}
