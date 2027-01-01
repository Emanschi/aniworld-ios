import XCTest
@testable import AniworldKit

final class AnnouncementTests: XCTestCase {
    private func issue(_ number: Int, user: String = "Emanschi", label: String = "announcement", date: String = "2027-01-01T12:00:00Z",
                       extra: String = "") -> String {
        #"{"number":\#(number),"title":"Titel \#(number)","body":"Hallo","html_url":"https://github.com/Emanschi/aniworld-ios/issues/\#(number)","#
            + #""created_at":"\#(date)","user":{"login":"\#(user)"},"labels":[{"name":"\#(label)"}]\#(extra)}"#
    }

    func testOnlyLabelledIssuesOfTheOwnerCount() throws {
        let json = "[" + [issue(1, date: "2026-12-30T12:00:00Z"), issue(2), issue(3, user: "jemand"), issue(4, label: "bug"),
                          issue(5, extra: #","pull_request":{"url":"x"}"#)].joined(separator: ",") + "]"
        XCTAssertEqual(try Announcement.parse(Data(json.utf8)).map(\.id), [2, 1])
        XCTAssertEqual(try Announcement.parse(Data("[]".utf8)), [])
        XCTAssertThrowsError(try Announcement.parse(Data(#"{"message":"API rate limit exceeded"}"#.utf8)))
    }

    func testUnreadAreNewAndRecent() throws {
        let all = try Announcement.parse(Data("[\(issue(1, date: "2026-11-01T12:00:00Z")),\(issue(2)),\(issue(3))]".utf8))
        let now = all[0].date.addingTimeInterval(3600)
        XCTAssertEqual(Announcement.unread(all, seen: [3], now: now).map(\.id), [2])
        XCTAssertEqual(Announcement.unread(all, seen: [], now: now.addingTimeInterval(40 * 86400)), [])
    }

    func testTextIsReducedToWhatTheAppShows() {
        let text = "<!-- intern -->\r\n## Wartung\r\n- **Heute** ab [hier](https://x.de)\r\n![Bild](https://x.de/a.png)\r\n\r\n\r\n\r\nDanke"
        XCTAssertEqual(Announcement.plain(text), "**Wartung**\n• **Heute** ab [hier](https://x.de)\n\nDanke")
    }
}
