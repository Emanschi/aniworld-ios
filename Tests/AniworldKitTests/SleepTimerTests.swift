import XCTest
@testable import AniworldKit

final class SleepTimerTests: XCTestCase {
    /// Plays `seconds` in half-second ticks; returns when it fired.
    private func play(_ timer: inout SleepTimer, from start: Double, seconds: Double) -> Double? {
        for i in 0...Int(seconds * 2) where timer.tick(isPlaying: true, uptime: start + Double(i) / 2) { return start + Double(i) / 2 }
        return nil
    }

    func testFiresAfterThePlayedTime() {
        var timer = SleepTimer(.minutes(15))
        XCTAssertNil(play(&timer, from: 100, seconds: 899))
        XCTAssertEqual(timer.shortText, "1 Min.")
        XCTAssertLessThan(timer.volume, 0.2)
        XCTAssertEqual(play(&timer, from: 999, seconds: 5), 1000)
        XCTAssertEqual(timer.volume, 0)
    }

    func testStandardComesFirstWithoutDuplicates() {
        XCTAssertEqual(SleepTimer.choices(standard: SleepTimer.mode(minutes: 30)),
                       [.minutes(30), .endOfEpisode, .minutes(15), .minutes(45), .minutes(60)])
        XCTAssertEqual(SleepTimer.choices(standard: SleepTimer.mode(minutes: 90)).count, 6)
        XCTAssertEqual(SleepTimer.choices(standard: SleepTimer.mode(minutes: 0)).first, .endOfEpisode)
    }

    func testPauseAndGapsDoNotCount() {
        var timer = SleepTimer(.minutes(15))
        XCTAssertNil(play(&timer, from: 0, seconds: 600))
        XCTAssertFalse(timer.tick(isPlaying: false, uptime: 601))
        // The next day: five minutes are still left.
        XCTAssertNil(play(&timer, from: 90_000, seconds: 299))
        // Suspended or loading without a pause in between.
        XCTAssertFalse(timer.tick(isPlaying: true, uptime: 99_999))
        XCTAssertEqual(timer.remaining, 1)
        XCTAssertEqual(SleepTimer(.minutes(30)).volume, 1)
    }

    func testEndOfEpisodeNeverFiresByTime() {
        var timer = SleepTimer(.endOfEpisode)
        XCTAssertNil(play(&timer, from: 0, seconds: 10_000))
        XCTAssertEqual(timer.shortText, "Folge")
        XCTAssertEqual(timer.volume, 1)
    }
}
