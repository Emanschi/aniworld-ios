import XCTest
@testable import AniworldSyncLogic

final class SideloadExpiryTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func testReadsProfileInsideSignedContainer() {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
        <key>CreationDate</key><date>2026-12-22T14:05:00Z</date>
        <key>ExpirationDate</key><date>2026-12-29T14:05:00Z</date></dict></plist>
        """
        let data = Data([0x30, 0x82, 0xff, 0x00]) + Data(plist.utf8) + Data([0xa0, 0x00, 0xfe])
        let expiry = SideloadExpiry(provisioningProfile: data)
        XCTAssertEqual(expiry?.expiresAt, date("2026-12-29T14:05:00Z"))
        XCTAssertEqual(expiry?.lifetime, 7 * 86_400)
        XCTAssertNil(SideloadExpiry(provisioningProfile: Data("nothing".utf8)))
    }

    func testRenewalWithoutReinstall() {
        let expiry = SideloadExpiry(expiresAt: date("2026-12-29T14:00:00Z"), lifetime: 7 * 86_400)
        XCTAssertEqual(expiry.effectiveEnd(renewedAt: nil), expiry.expiresAt)
        XCTAssertEqual(expiry.effectiveEnd(renewedAt: date("2026-12-27T10:00:00Z")), date("2027-01-03T10:00:00Z"))
        // Installed again later: the old note no longer counts.
        XCTAssertEqual(expiry.effectiveEnd(renewedAt: date("2026-12-01T10:00:00Z")), expiry.expiresAt)
    }

    func testReminderDate() {
        let end = date("2026-12-29T14:00:00Z"), now = date("2026-12-22T14:00:00Z")
        func plan(_ days: Int, _ now: Date, _ end: Date) -> Date? {
            SideloadExpiry.reminderDate(end: end, leadDays: days, now: now, calendar: calendar)
        }
        XCTAssertEqual(plan(1, now, end), date("2026-12-28T14:00:00Z"))
        XCTAssertEqual(plan(3, now, end), date("2026-12-26T14:00:00Z"))
        XCTAssertEqual(plan(7, now, end), date("2026-12-28T14:00:00Z"), "7 days before is already over")
        XCTAssertNil(plan(1, date("2026-12-28T20:00:00Z"), end))
        // At night: the evening before.
        XCTAssertEqual(plan(1, now, date("2026-12-29T03:00:00Z")), date("2026-12-27T19:00:00Z"))
        XCTAssertEqual(plan(1, now, date("2026-12-29T23:00:00Z")), date("2026-12-28T19:00:00Z"))
    }
}
