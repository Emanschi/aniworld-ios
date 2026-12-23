import XCTest
import AniworldKit
@testable import AniworldSyncLogic

final class WatchedDownloadsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func ep(_ season: Int, _ number: Int) -> EpisodeRef {
        EpisodeRef(seriesSlug: "a", season: season, number: number, url: URL(string: "https://example.org/x")!)
    }
    private func watched(_ offset: TimeInterval, _ value: Bool = true) -> EpisodeProgress {
        EpisodeProgress(position: 10, duration: 100, watched: value, updatedAt: now.addingTimeInterval(offset))
    }
    private func item(_ e: EpisodeRef, _ offset: TimeInterval) -> WatchedDownloads.Item {
        .init(id: e.id, createdAt: now.addingTimeInterval(offset))
    }

    func testRemovesOnlyEpisodesWatchedAfterDownload() {
        let items = (1...5).map { item(ep(1, $0), 0) }
        let progress = [ep(1, 1).id: watched(10), ep(1, 2).id: watched(-10), ep(1, 3).id: watched(10, false),
                        ep(1, 4).id: watched(10)]
        XCTAssertEqual(WatchedDownloads.removable(items, progress: progress, playing: ep(1, 4).id), [ep(1, 1).id])
    }

    func testWorthLoadingSkipsWatched() {
        let list = [ep(1, 1), ep(1, 2), ep(1, 3)]
        let result = WatchedDownloads.worthLoading(list, progress: [ep(1, 1).id: watched(0), ep(1, 2).id: watched(0, false)])
        XCTAssertEqual(result.map(\.number), [2, 3])
    }

    func testManualDeleteFindsWatchedRegardlessOfDate() {
        let progress = [ep(1, 1).id: watched(-99), ep(1, 2).id: watched(0, false)]
        XCTAssertEqual(WatchedDownloads.watched((1...3).map { ep(1, $0).id }, progress: progress), [ep(1, 1).id])
    }

    func testRefillTakesNextOpenEpisodesAcrossSeasons() {
        let list = [ep(0, 1), ep(2, 1), ep(2, 2), ep(1, 1), ep(1, 2), ep(1, 3)]
        let start = WatchedDownloads.RefillStart(season: 1, number: 2)
        let all = WatchedDownloads.refillTargets(list, from: start, count: 3, progress: [:], skipped: [])
        XCTAssertEqual(all.map(\.id), [ep(1, 2).id, ep(1, 3).id, ep(2, 1).id])
        let some = WatchedDownloads.refillTargets(list, from: start, count: 3, progress: [ep(1, 2).id: watched(0)],
                                                  skipped: [ep(2, 1).id])
        XCTAssertEqual(some.map(\.id), [ep(1, 3).id, ep(2, 2).id])
    }

    func testRefillIgnoresAnnouncedEpisodes() {
        var next = ep(1, 2)
        next.isUpcoming = true
        XCTAssertTrue(WatchedDownloads.refillTargets([ep(1, 1), next], from: .init(season: 1, number: 2), count: 3,
                                                     progress: [:], skipped: []).isEmpty)
    }

    func testSlugOfEpisode() {
        XCTAssertEqual(WatchedDownloads.slug(ofEpisode: "one-shot-s2e13"), "one-shot")
        XCTAssertNil(WatchedDownloads.slug(ofEpisode: "x"))
    }

    func testOfflineNextNeverSkipsAGap() {
        XCTAssertEqual(WatchedDownloads.next(after: ep(1, 1), downloaded: [ep(1, 1), ep(1, 2)])?.number, 2)
        XCTAssertNil(WatchedDownloads.next(after: ep(1, 1), downloaded: [ep(1, 1), ep(1, 3)]))
        XCTAssertNil(WatchedDownloads.next(after: ep(1, 1), downloaded: [ep(1, 3), ep(2, 1)]))
        XCTAssertEqual(WatchedDownloads.next(after: ep(1, 12), downloaded: [ep(1, 12), ep(2, 1)])?.season, 2)
        XCTAssertNil(WatchedDownloads.next(after: ep(0, 1), downloaded: [ep(0, 1), ep(1, 1)]))
    }

    func testNextEpisodeIsOfferedInTheLastPart() {
        func offers(_ position: Double, _ duration: Double) -> Bool {
            EpisodeProgress.offersNext(position: position, duration: duration)
        }
        XCTAssertFalse(offers(1290, 1440))
        XCTAssertTrue(offers(1296, 1440))
        XCTAssertFalse(offers(1440, 1440))
        // A film: not already 12 minutes before the end.
        XCTAssertFalse(offers(6600, 7200))
        XCTAssertTrue(offers(6900, 7200))
        XCTAssertFalse(offers(0, 0))
    }
}
