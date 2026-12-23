import XCTest
@testable import AniworldSyncLogic

final class SettingsMergeTests: XCTestCase {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let settings = [SyncedSetting("on", .bool), SyncedSetting("days", .int(1...7)),
                            SyncedSetting("mode", .text(["ask", "off"])), SyncedSetting("order", .list(["a", "b"]))]
    private func entry(_ value: SettingValue, _ offset: Double) -> SettingEntry {
        SettingEntry(value: value, updatedAt: now.addingTimeInterval(offset))
    }

    func testValuesKeepTheirTypeInJSON() throws {
        let entries: SettingsMerge.Entries = ["on": entry(.bool(true), 0), "days": entry(.int(1), 0),
                                              "mode": entry(.text("ask"), 0), "order": entry(.list(["b", "a"]), 0)]
        let snapshot = SyncSnapshot(deviceID: "A", deviceName: "", state: LibraryState(), settings: entries)
        let data = try JSONEncoder().encode(snapshot)
        XCTAssertEqual(try JSONDecoder().decode(SyncSnapshot.self, from: data).settings, entries)
        // Files of older versions and other apps have no settings; one bad entry doesn't cost the rest.
        let old = Data(#"{"schemaVersion":1,"deviceID":"B"}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(SyncSnapshot.self, from: old).settings, [:])
        let odd = Data(#"{"schemaVersion":1,"deviceID":"B","settings":{"x":{"value":{}},"on":{"value":false,"updatedAt":5}}}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(SyncSnapshot.self, from: odd).settings.keys.sorted(), ["on"])
    }

    func testNewestChangeWinsInAnyOrder() {
        let a = ["on": entry(.bool(true), -10), "days": entry(.int(2), -50)]
        let b = ["on": entry(.bool(false), -20), "days": entry(.int(5), -40)]
        let expected = ["on": a["on"]!, "days": b["days"]!]
        XCTAssertEqual(SettingsMerge.merge(local: a, remote: [b], settings: settings, now: now), expected)
        XCTAssertEqual(SettingsMerge.merge(local: b, remote: [a], settings: settings, now: now), expected)
        XCTAssertEqual(SettingsMerge.merge(local: expected, remote: [a, b], settings: settings, now: now), expected)
        let x = ["on": entry(.bool(true), 0)], y = ["on": entry(.bool(false), 0)]
        XCTAssertEqual(SettingsMerge.merge(local: x, remote: [y], settings: settings, now: now),
                       SettingsMerge.merge(local: y, remote: [x], settings: settings, now: now))
    }

    func testFirstSyncedDeviceSetsTheStartValue() {
        let phone = SettingsMerge.track(current: ["on": .bool(true)], known: nil, now: now)
        let phoneSynced = SettingsMerge.merge(local: phone, remote: [], settings: settings, now: now)
        XCTAssertEqual(phoneSynced["on"], entry(.bool(true), 0))
        XCTAssertEqual(SettingsMerge.merge(local: phone, remote: [], settings: settings, now: now, complete: false), phone)
        // Updated days later with another old value: it follows, but brings along what only it has.
        let later = now.addingTimeInterval(86_400)
        let pad = SettingsMerge.track(current: ["on": .bool(false), "days": .int(3)], known: nil, now: later)
        let padSynced = SettingsMerge.merge(local: pad, remote: [phoneSynced], settings: settings, now: later)
        XCTAssertEqual(padSynced["on"], phoneSynced["on"])
        XCTAssertEqual(padSynced["days"], entry(.int(3), 86_400))
    }

    func testTrackDatesOnlyRealChanges() {
        let known = ["on": entry(.bool(true), -10), "days": entry(.int(3), 500)]
        XCTAssertEqual(SettingsMerge.track(current: ["on": .bool(true), "days": .int(3)], known: known, now: now), known)
        let changed = SettingsMerge.track(current: ["on": .bool(false), "days": .int(4)], known: known, now: now)
        XCTAssertEqual(changed["on"], entry(.bool(false), 0))
        XCTAssertGreaterThan(changed["days"]!.updatedAt, known["days"]!.updatedAt, "a clock ahead must not block changes")
    }

    func testUnknownAndInvalidValuesAreIgnored() {
        let remote = ["on": entry(.text("x"), 9), "days": entry(.int(99), 9), "mode": entry(.text("new"), 9),
                      "order": entry(.list(["c"]), 9), "future": entry(.bool(true), 9)]
        let local = ["mode": entry(.text("off"), -9)]
        XCTAssertEqual(SettingsMerge.merge(local: local, remote: [remote], settings: settings, now: now), local)
    }

    func testConflictChoices() {
        let local = ["on": entry(.bool(true), 10), "days": entry(.int(1), 0)]
        let remote = ["on": entry(.bool(false), 5)]
        let adopted = SettingsMerge.adopt(local: local, remote: [remote], settings: settings)
        XCTAssertEqual(adopted, ["on": remote["on"]!, "days": local["days"]!])
        let ahead = ["on": entry(.bool(false), 900)]
        let kept = SettingsMerge.assertLocal(local, over: [ahead], now: now)
        XCTAssertEqual(SettingsMerge.merge(local: ahead, remote: [kept], settings: settings, now: now)["on"]?.value, .bool(true))
    }

    func testMeasuredIntroLength() {
        XCTAssertEqual(IntroLength.measured(from: 61.2, to: 150.9), 90)
        XCTAssertNil(IntroLength.measured(from: 100, to: 90))
        XCTAssertNil(IntroLength.measured(from: 0, to: 2))
        XCTAssertNil(IntroLength.measured(from: 0, to: 900))
    }

    func testReinstallIsDetectedByTheNewDate() {
        let expiry = SideloadExpiry(expiresAt: now, lifetime: 7 * 86_400)
        XCTAssertEqual(expiry.signedAt, now.addingTimeInterval(-7 * 86_400))
        XCTAssertFalse(expiry.isReinstalled(previousEnd: nil))
        XCTAssertFalse(expiry.isReinstalled(previousEnd: now))
        XCTAssertTrue(expiry.isReinstalled(previousEnd: now.addingTimeInterval(-86_400)))
    }
}
