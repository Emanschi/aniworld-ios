import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AniworldKit
@testable import AniworldSyncLogic

/// Against a small WebDAV server in memory.
final class WebDavStoreTests: XCTestCase {
    override func setUp() { FakeDav.reset() }

    private func account(_ url: String = "https://cloud.test/dav", password: String = "geheim", folder: String = "Mein Ordner") -> WebDavAccount {
        WebDavAccount(url: url, user: "ich", password: password, folder: folder)
    }

    private func store(_ account: WebDavAccount? = nil) throws -> WebDavStore {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeDav.self]
        return try WebDavStore(account: account ?? self.account(), session: URLSession(configuration: config))
    }

    private func snapshot(_ id: String) -> SyncSnapshot {
        SyncSnapshot(deviceID: id, deviceName: "Gerät \(id)", state: LibraryState())
    }

    func testCreatesFoldersAndExchangesSnapshots() async throws {
        let store = try store()
        let empty = try await store.readRemote(ownDeviceID: "a")
        XCTAssertTrue(empty.snapshots.isEmpty && empty.isComplete)
        try await store.write(snapshot("a"))
        try await store.write(snapshot("b"))
        try await store.write(snapshot("a"))
        XCTAssertEqual(FakeDav.files.keys.sorted(), ["a", "b"].map { "/dav/Mein Ordner/.aniworld-sync/devices/\($0).json" })
        let read = try await store.readRemote(ownDeviceID: "a")
        XCTAssertEqual(read.snapshots.map(\.deviceID), ["b"])
        XCTAssertEqual(read.snapshots.first?.deviceName, "Gerät b")
    }

    func testUnreadableFilesAreCounted() async throws {
        let store = try store()
        try await store.write(snapshot("b"))
        FakeDav.files["/dav/Mein Ordner/.aniworld-sync/devices/c.json"] = Data("{".utf8)
        let read = try await store.readRemote(ownDeviceID: "a")
        XCTAssertEqual(read.snapshots.map(\.deviceID), ["b"])
        XCTAssertEqual(read.unreadable, 1)
        XCTAssertFalse(read.isComplete)
    }

    func testFindsNextcloudFromTheBrowserAddress() async throws {
        FakeDav.folders = ["/wolke/remote.php/dav/files/ich/"]
        for url in ["cloud.test/wolke", "https://cloud.test/wolke/index.php/apps/files/?dir=/", "https://cloud.test/wolke/apps/dashboard/"] {
            let found = try await store(account(url)).connect()
            XCTAssertEqual(found.url, "https://cloud.test/wolke/remote.php/dav/files/ich/", url)
        }
        FakeDav.folders = ["/dav/"]
        let direct = try await store().connect()
        XCTAssertEqual(direct.url, "https://cloud.test/dav/")
    }

    func testWrongPasswordIsNamedAndNeverShown() async throws {
        do {
            _ = try await store(account(password: "falsch")).connect()
            XCTFail("expected an error")
        } catch let error as WebDavError {
            XCTAssertEqual(error.status, 401)
            XCTAssertEqual(EventLog.summary(of: error), "WebDAV 401")
        }
        XCTAssertFalse("\(account())".contains("geheim"))
        XCTAssertThrowsError(try store(account("http://cloud.test")))
        XCTAssertThrowsError(try store(account("")))
    }
}

/// Files written by the Android app, and one damaged entry.
final class AndroidFormatTests: XCTestCase {
    func testReadsAFileOfTheAndroidApp() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "android-sync", withExtension: "json", subdirectory: "Fixtures"))
        let snapshot = try JSONDecoder().decode(SyncSnapshot.self, from: Data(contentsOf: url))
        let state = snapshot.state
        XCTAssertEqual(state.favorites.map(\.id), ["beispiel-serie"])
        XCTAssertEqual(state.favoriteTombstones.count, 1)
        XCTAssertEqual(state.history.count, 1)
        XCTAssertEqual(state.historyTombstones.count, 1)
        XCTAssertNotNil(state.historyClearedAt)
        XCTAssertEqual(state.progress.values.map(\.position), [321.5])
        XCTAssertEqual(state.languages.count, 1)
        XCTAssertEqual(state.customSkips.count, 1)
        XCTAssertEqual(state.introLengths.map(\.seconds), [88])
        XCTAssertEqual(snapshot.statsState.sessions.count, 1)
        XCTAssertEqual(snapshot.statsState.seriesMeta.count, 1)
        XCTAssertEqual(snapshot.statsState.dataUsage.count, 1)
        XCTAssertEqual(snapshot.settings["settings.autoplayNext"]?.value, .bool(false))
        XCTAssertEqual(snapshot.settings["settings.refillCount"]?.value, .int(4))
        XCTAssertEqual(snapshot.settings["settings.languagePriority"]?.value, .list(["ger-sub", "ger-dub", "eng-sub"]))
    }

    func testOneBadEntryDoesNotCostTheFile() throws {
        let json = #"{"schemaVersion":1,"deviceID":"x","favorites":[{"kaputt":1}],"progress":{"a":5},"favoriteTombstones":{"s":1,"t":"x"},"statsSessions":"?"}"#
        let snapshot = try JSONDecoder().decode(SyncSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(snapshot.state.favoriteTombstones.keys.sorted(), ["s"])
        XCTAssertTrue(snapshot.state.favorites.isEmpty && snapshot.state.progress.isEmpty)
    }
}

private final class FakeDav: URLProtocol {
    nonisolated(unsafe) static var folders: Set<String> = []
    nonisolated(unsafe) static var files: [String: Data] = [:]
    static func reset() { folders = ["/dav/"]; files = [:] }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let (status, data) = answer()
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func answer() -> (Int, Data) {
        let login = "Basic " + Data("ich:geheim".utf8).base64EncodedString()
        guard request.value(forHTTPHeaderField: "Authorization") == login else { return (401, Data()) }
        let encoded = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.percentEncodedPath
        let path = encoded.removingPercentEncoding!
        func parent(_ path: String) -> String {
            path.split(separator: "/").dropLast().reduce("/") { $0 + $1 + "/" }
        }
        switch request.httpMethod {
        case "PROPFIND":
            guard Self.folders.contains(path) else { return (404, Data()) }
            var xml = #"<?xml version="1.0"?><D:multistatus xmlns:D="DAV:"><D:response><D:href>\#(encoded)</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop></D:propstat></D:response>"#
            for name in Self.files.keys.sorted() where parent(name) == path {
                let href = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!
                xml += "<D:response><D:href>\(href)</D:href><D:propstat><D:prop><D:resourcetype/></D:prop></D:propstat></D:response>"
            }
            return (207, Data((xml + "</D:multistatus>").utf8))
        case "MKCOL":
            if Self.folders.contains(path) { return (405, Data()) }
            guard Self.folders.contains(parent(path)) else { return (409, Data()) }
            Self.folders.insert(path)
            return (201, Data())
        case "PUT":
            guard Self.folders.contains(parent(path)) else { return (409, Data()) }
            Self.files[path] = request.httpBody ?? request.httpBodyStream.map(Self.read) ?? Data()
            return (201, Data())
        case "GET": return Self.files[path].map { (200, $0) } ?? (404, Data())
        default: return (405, Data())
        }
    }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var out = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while case let n = stream.read(&buffer, maxLength: buffer.count), n > 0 { out.append(contentsOf: buffer[..<n]) }
        return out
    }
}
