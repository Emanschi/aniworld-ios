import XCTest
import AniworldKit
@testable import AniworldSyncLogic

final class SafeStorageTests: XCTestCase {
    private var folder: URL!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func series(_ slug: String) -> SeriesSummary {
        SeriesSummary(slug: slug, title: slug, url: URL(string: "https://aniworld.to/anime/\(slug)")!)
    }

    private func sample() -> LibraryFile {
        var file = LibraryFile()
        file.favorites = [FavoriteEntry(series: series("a"), addedAt: now), FavoriteEntry(series: series("b"), addedAt: now)]
        file.progress = ["a-s1e1": EpisodeProgress(position: 10, duration: 100, watched: false, updatedAt: now)]
        file.introLengths = [IntroLength(seriesSlug: "a", seconds: 90, updatedAt: now)]
        return file
    }

    private func copies() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("-unlesbar-") }
    }

    func testIntactFileLoadsWithoutCopy() throws {
        let url = folder.appendingPathComponent("library.json")
        try JSONEncoder().encode(sample()).write(to: url)
        guard case .ok(let file) = SafeFile.load(LibraryFile.self, from: url) else { return XCTFail("not loaded") }
        XCTAssertEqual(file.favorites.count, 2)
        XCTAssertEqual(file.introLengths.first?.seconds, 90)
        XCTAssertEqual(try copies(), [])
    }

    func testOneBrokenEntryKeepsTheRestAndACopy() throws {
        let url = folder.appendingPathComponent("library.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(sample())) as? [String: Any])
        var favorites = try XCTUnwrap(json["favorites"] as? [Any])
        favorites[0] = ["series": 5]
        json["favorites"] = favorites
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        guard case .ok(let file) = SafeFile.load(LibraryFile.self, from: url) else { return XCTFail("not loaded") }
        XCTAssertEqual(file.favorites.map(\.id), ["b"])
        XCTAssertEqual(file.progress.count, 1)
        XCTAssertEqual(try copies().count, 1)
    }

    func testDamagedFileIsPreserved() throws {
        let url = folder.appendingPathComponent("library.json")
        try Data("{\"favorites\": [".utf8).write(to: url)
        guard case .damaged(let copy) = SafeFile.load(LibraryFile.self, from: url) else { return XCTFail("not damaged") }
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(copy)), Data("{\"favorites\": [".utf8))
        for i in 1...5 { SafeFile.preserve(url, now: now.addingTimeInterval(Double(i))) }
        XCTAssertEqual(try copies().count, SafeFile.keepCopies)
    }

    func testMissingFile() {
        guard case .missing = SafeFile.load(LibraryFile.self, from: folder.appendingPathComponent("x.json")) else {
            return XCTFail("should be missing")
        }
    }

    /// Backups written before 0.6.1 have no intro lengths.
    func testOldLibraryStateStillDecodes() throws {
        var state = LibraryState(favorites: [FavoriteEntry(series: series("a"), addedAt: now)])
        state.introLengths = [IntroLength(seriesSlug: "a", seconds: 90, updatedAt: now)]
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        json["introLengths"] = nil
        json["introLengthTombstones"] = nil
        let old = try JSONDecoder().decode(LibraryState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.favorites.count, 1)
        XCTAssertEqual(old.introLengths, [])
    }

    // MARK: Intro lengths

    private func length(_ s: Int, _ offset: TimeInterval, episode: Int? = nil) -> IntroLength {
        IntroLength(seriesSlug: "a", season: episode == nil ? nil : 1, episode: episode, seconds: s,
                    updatedAt: now.addingTimeInterval(offset))
    }

    func testIntroLengthMerge() {
        let a = LibraryState(introLengths: [length(80, -100), length(60, -10, episode: 2)])
        let b = LibraryState(introLengths: [length(95, -50)])
        let merged = LibraryMerge.merge([a, b], now: now)
        XCTAssertEqual(merged, LibraryMerge.merge([b, a], now: now))
        XCTAssertEqual(merged.introLengths.map(\.seconds).sorted(), [60, 95])
        let removed = LibraryState(introLengthTombstones: [length(0, 0).key: now.addingTimeInterval(-5)])
        XCTAssertEqual(LibraryMerge.merge([merged, removed], now: now).introLengths.map(\.seconds), [60])
    }

    func testKeepLocalPreservesIntroLengths() {
        let local = LibraryState(introLengths: [length(80, -100)])
        let remote = LibraryState(resetAt: now.addingTimeInterval(-1))
        let kept = SyncPlanner.assertLocal(local, over: [remote], now: now)
        XCTAssertEqual(LibraryMerge.merge([kept, remote], now: now).introLengths.map(\.seconds), [80])
    }
}
