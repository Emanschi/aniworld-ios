import Foundation
import Observation
import UserNotifications

/// Erinnert daran, die App rechtzeitig neu zu sideloaden, bevor iOS sie nicht mehr öffnet.
@MainActor
@Observable
final class SideloadReminderScheduler {
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let signature: SideloadExpiry?
    private var renewedAt: Date?

    private static let identifier = "sideload.reminder"
    private static let renewedKey = "sideload.renewedAt"
    private static let signatureKey = "sideload.signatureEnd"

    init(settings: SettingsStore, defaults: UserDefaults = .standard) {
        self.settings = settings
        self.defaults = defaults
        signature = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { SideloadExpiry(provisioningProfile: $0) }
        renewedAt = defaults.object(forKey: Self.renewedKey) as? Date
        if let signature {
            // Neu installiert: Ab jetzt zählt nur noch das neue Datum, nicht mehr das von Hand gemeldete Erneuern.
            if signature.isReinstalled(previousEnd: defaults.object(forKey: Self.signatureKey) as? Date) {
                renewedAt = nil
                defaults.removeObject(forKey: Self.renewedKey)
            }
            defaults.set(signature.expiresAt, forKey: Self.signatureKey)
        }
    }

    /// Wann die App zuletzt per Sideload installiert wurde.
    var signedAt: Date? { signature?.signedAt }

    /// Ablauf der Signatur; nil, wenn die App keinen kennt (z. B. dauerhaft signiert).
    var expiresAt: Date? { signature?.effectiveEnd(renewedAt: renewedAt) }

    /// Die App läuft noch, obwohl das bekannte Datum vorbei ist: Sie wurde ohne Neuinstallation erneuert.
    var isDateOutdated: Bool { expiresAt.map { $0 <= Date() } ?? false }

    /// Der Nutzer hat die App gerade in AltStore/SideStore erneuert.
    func markRenewed() {
        let now = Date()
        renewedAt = now
        defaults.set(now, forKey: Self.renewedKey)
        Task { await reschedule() }
    }

    func reschedule(now: Date = Date(), calendar: Calendar = .current) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        guard settings.sideloadReminder, let end = expiresAt,
              let date = SideloadExpiry.reminderDate(end: end, leadDays: settings.sideloadReminderDays, now: now,
                                                     calendar: calendar) else { return }
        let content = UNMutableNotificationContent()
        content.title = "AniWorld bald neu installieren"
        content.body = "Die App läuft am \(Self.format(end)) ab und lässt sich danach nicht mehr öffnen. Erneuere sie vorher per Sideload."
        content.sound = .default
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger))
    }

    /// "Dienstag, 29. Dezember um 14:05"
    static func format(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.dateFormat = "EEEE, d. MMMM 'um' HH:mm"
        return formatter.string(from: date)
    }
}
