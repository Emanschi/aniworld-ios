import XCTest
@testable import AniworldSharedLogic

final class ProvisionedAppGroupsTests: XCTestCase {
    private let base = "group.com.aniworldios.app"

    private func profile(_ entitlements: String) -> Data {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
        <key>Entitlements</key><dict>\(entitlements)</dict></dict></plist>
        """
        return Data([0x30, 0x82, 0xff, 0x00]) + Data(plist.utf8) + Data([0xa0, 0x00, 0xfe])
    }

    func testFindsGroupRenamedBySideloader() {
        let data = profile("""
        <key>com.apple.security.application-groups</key>
        <array><string>group.a.other</string><string>group.com.aniworldios.app.TEAM123456</string></array>
        """)
        XCTAssertEqual(ProvisionedAppGroups.ids(inProfile: data, base: base),
                       ["group.com.aniworldios.app.TEAM123456", "group.a.other"])
        // A slice doesn't start at index 0.
        XCTAssertEqual(ProvisionedAppGroups.ids(inProfile: (Data([1, 2, 3]) + data).dropFirst(3), base: base).count, 2)
    }

    func testNoGroups() {
        XCTAssertEqual(ProvisionedAppGroups.ids(inProfile: profile(""), base: base), [])
        XCTAssertEqual(ProvisionedAppGroups.ids(inProfile: Data("nothing".utf8), base: base), [])
    }
}
