import Foundation

/// App Groups the signature of the installed app really allows, read from `embedded.mobileprovision`.
///
/// Every sideloader renames the group when it signs with the user's Apple ID (iloader, AltStore:
/// `group.com.aniworldios.app.<TEAMID>`), but only some write the new name into the Info.plist (`ALTAppGroups`).
/// The profile always has it. Pure logic, tested on Linux.
enum ProvisionedAppGroups {
    /// Groups in the profile (a signed container with a readable property list inside); our own names first,
    /// otherwise sorted, so app and widget choose the same one.
    static func ids(inProfile data: Data, base: String) -> [String] {
        guard let start = data.range(of: Data("<?xml".utf8)),
              case let rest = Data(data[start.lowerBound...]),
              let end = rest.range(of: Data("</plist>".utf8)),
              let plist = try? PropertyListSerialization.propertyList(
                  from: rest.subdata(in: 0..<end.upperBound), format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String] else { return [] }
        let sorted = groups.sorted()
        return sorted.filter { $0.hasPrefix(base) } + sorted.filter { !$0.hasPrefix(base) }
    }
}
