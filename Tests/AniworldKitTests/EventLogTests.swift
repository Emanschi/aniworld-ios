import XCTest
@testable import AniworldKit

final class EventLogTests: XCTestCase {
    private func makeURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("eventlog-\(UUID().uuidString).json")
    }

    func testErrorsNeverNameSeriesOrSearch() {
        let search = URL(string: "https://aniworld.to/api/search/suggest?term=geheim")!
        XCTAssertEqual(EventLog.summary(of: AniworldError.http(status: 404, url: search)),
                       "HTTP 404 · aniworld.to/api/search/suggest")
        let series = URL(string: "https://aniworld.to/anime/stream/geheim/staffel-1/episode-2")!
        XCTAssertEqual(EventLog.summary(of: AniworldError.http(status: 500, url: series)),
                       "HTTP 500 · aniworld.to/anime/stream/…/…/…")
        let file = NSError(domain: NSCocoaErrorDomain, code: 4, userInfo: [NSLocalizedDescriptionKey: "„geheim.mp4“ fehlt"])
        XCTAssertFalse(EventLog.summary(of: file).contains("geheim"))
        XCTAssertTrue(EventLog.summary(of: file).hasSuffix(" 4"))
    }

    func testOutsideTextIsCleaned() {
        let text = EventLog.clean("Gesperrt: 203.0.113.7 2001:db8::1 name@example.org https://x.example/a?t=1 ```\n"
                                  + String(repeating: "a1", count: 20))
        for secret in ["203.0", "2001", "db8", "example", "`", "\n", "a1a1"] {
            XCTAssertFalse(text.contains(secret), "\(secret) in \(text)")
        }
        XCTAssertTrue(EventLog.clean("/ · „AniWorld“ · 12345 Zeichen").contains("„AniWorld“ · 12345"))
    }

    func testRepeatsCollapseAndOldestGo() {
        let log = EventLog(url: nil)
        log.add("Suche gestartet")
        log.add("Suche gestartet")
        XCTAssertEqual(log.events.map(\.count), [2])
        for _ in 0..<EventLog.capacity {
            log.add("A")
            log.add("B")
        }
        XCTAssertEqual(log.events.count, EventLog.capacity)
        XCTAssertEqual(log.events.last?.text, "B")
    }

    func testCancellationIsNoError() {
        let log = EventLog(url: nil)
        log.add("Suche fehlgeschlagen", error: CancellationError())
        log.add("Suche fehlgeschlagen", error: AniworldError.cancelled)
        log.add("Suche fehlgeschlagen", error: URLError(.cancelled))
        XCTAssertTrue(log.events.isEmpty)
    }

    func testSurvivesRestartAndClear() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = EventLog(url: url)
        log.add("Stream startet", hoster: "VOE")
        log.flush()
        XCTAssertEqual(EventLog(url: url).events, log.events)
        log.clear()
        log.flush()
        XCTAssertTrue(EventLog(url: url).events.isEmpty)
    }

    func testReportFitsIntoLinkAndKeepsNewest() throws {
        let now = Date()
        let events = (0..<100).map {
            LoggedEvent(date: now.addingTimeInterval(Double($0 - 100) * 60), text: "Übertragung für Schritt \($0)",
                        detail: "HTTP 404 · aniworld.to/anime/stream/…", isError: true, count: 1)
        }
        let report = ErrorReport(events: events, environment: ["App 0.6.2"], now: now)
        XCTAssertLessThanOrEqual(report.issueURL.absoluteString.count, ErrorReport.maxURLLength)
        XCTAssertTrue(report.text.hasPrefix("App 0.6.2\n"))
        XCTAssertTrue(report.text.contains("Schritt 99 ("))
        XCTAssertFalse(report.text.contains("Schritt 0 ("))
        let query = try XCTUnwrap(URLComponents(url: report.issueURL, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(query.first?.value, "Fehler: Übertragung für Schritt 99")
        XCTAssertTrue(try XCTUnwrap(query.last?.value).contains(report.text))
    }

    func testEmptyReport() {
        XCTAssertTrue(ErrorReport(events: [], environment: ["App"]).text.contains("Noch keine Ereignisse"))
        XCTAssertEqual(ErrorReport.age(59), "vor 59 s")
        XCTAssertEqual(ErrorReport.age(3600), "vor 1 h")
    }
}
