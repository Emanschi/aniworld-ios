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

    func testOfflineNextNeverSkipsAGap() {
        XCTAssertEqual(WatchedDownloads.next(after: ep(1, 1), downloaded: [ep(1, 1), ep(1, 2)])?.number, 2)
        XCTAssertNil(WatchedDownloads.next(after: ep(1, 1), downloaded: [ep(1, 1), ep(1, 3)]))
        XCTAssertNil(WatchedDownloads.next(after: ep(1, 1), downloaded: [ep(1, 3), ep(2, 1)]))
        XCTAssertEqual(WatchedDownloads.next(after: ep(1, 12), downloaded: [ep(1, 12), ep(2, 1)])?.season, 2)
        XCTAssertNil(WatchedDownloads.next(after: ep(0, 1), downloaded: [ep(0, 1), ep(1, 1)]))
    }
}
