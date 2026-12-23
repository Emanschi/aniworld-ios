import Foundation

/// When the signature of the sideloaded app ends. iOS then refuses to open the app until it is installed or
/// renewed again (7 days with a free Apple ID). Pure logic, tested on Linux.
struct SideloadExpiry: Equatable, Sendable {
    /// End of the signature the app was installed with.
    var expiresAt: Date
    /// How long one signature lasts (7 days with a free Apple ID).
    var lifetime: TimeInterval

    init(expiresAt: Date, lifetime: TimeInterval) {
        self.expiresAt = expiresAt
        self.lifetime = lifetime
    }

    /// Reads `embedded.mobileprovision`: a signed container with a readable property list inside.
    init?(provisioningProfile data: Data) {
        guard let start = data.range(of: Data("<?xml".utf8)),
              case let rest = Data(data[start.lowerBound...]),
              let end = rest.range(of: Data("</plist>".utf8)),
              let plist = try? PropertyListSerialization.propertyList(
                  from: rest.subdata(in: 0..<end.upperBound), format: nil) as? [String: Any],
              let expires = plist["ExpirationDate"] as? Date else { return nil }
        expiresAt = expires
        let created = plist["CreationDate"] as? Date
        lifetime = max(created.map { expires.timeIntervalSince($0) } ?? 0, 86_400)
    }

    /// When the signature was made, i.e. (nearly) when the app was last sideloaded.
    var signedAt: Date { expiresAt.addingTimeInterval(-lifetime) }

    /// The app was installed again since `previousEnd` was noted: it carries another date now.
    func isReinstalled(previousEnd: Date?) -> Bool {
        previousEnd.map { abs($0.timeIntervalSince(expiresAt)) > 1 } ?? false
    }

    /// AltStore and SideStore renew the signature without a new installation; the app then still carries the old
    /// date. `renewedAt` is when the user said they renewed it.
    func effectiveEnd(renewedAt: Date?) -> Date {
        guard let renewedAt else { return expiresAt }
        return max(expiresAt, renewedAt.addingTimeInterval(lifetime))
    }

    /// When to remind: `leadDays` (1...7) before the end. If that is already over (e.g. 7 days before with a
    /// 7-day signature), one day before. Never at night: then the evening before.
    static func reminderDate(end: Date, leadDays: Int, now: Date, calendar: Calendar) -> Date? {
        for days in [min(max(leadDays, 1), 7), 1] {
            guard let raw = calendar.date(byAdding: .day, value: -days, to: end) else { continue }
            let date = daytime(raw, calendar: calendar)
            if date > now { return date }
        }
        return nil
    }

    private static func daytime(_ date: Date, calendar: Calendar) -> Date {
        let hour = calendar.component(.hour, from: date)
        if hour >= 9 && hour < 21 { return date }
        let day = hour < 9 ? (calendar.date(byAdding: .day, value: -1, to: date) ?? date) : date
        return calendar.date(bySettingHour: 19, minute: 0, second: 0, of: day) ?? date
    }
}
