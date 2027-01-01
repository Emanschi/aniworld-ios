import SwiftUI
import Observation
import UserNotifications
import AniworldKit

/// Loads announcements from GitHub (see `Announcement`) and remembers which were read.
@MainActor
@Observable
final class AnnouncementCenter {
    static let shared = AnnouncementCenter()

    private(set) var all: [Announcement] = []
    private var seen: Set<Int>

    /// Waiting to be shown.
    var unread: [Announcement] { Announcement.unread(all, seen: seen) }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var isLoading = false
    private static let cacheKey = "announcements.cache"
    private static let seenKey = "announcements.seen"
    private static let notifiedKey = "announcements.notified"
    private static let lastCheckKey = "announcements.lastCheck"
    private static let etagKey = "announcements.etag"
    /// GitHub allows 60 requests per hour and address, shared with the update check.
    private static let throttle: TimeInterval = 15 * 60

    private init() {
        seen = Set(defaults.array(forKey: Self.seenKey) as? [Int] ?? [])
        if let data = defaults.data(forKey: Self.cacheKey) {
            all = (try? JSONDecoder().decode([Announcement].self, from: data)) ?? []
        }
    }

    /// - Parameter force: asks even if it just did, for when the user opens the list.
    func check(force: Bool = false) async {
        if isLoading { return }
        if !force, let last = defaults.object(forKey: Self.lastCheckKey) as? Date, abs(Date().timeIntervalSince(last)) < Self.throttle { return }
        isLoading = true
        defer { isLoading = false }
        var request = URLRequest(url: Announcement.source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("AniWorld-iOS/\(AppVersion.version)", forHTTPHeaderField: "User-Agent")
        if let etag = defaults.string(forKey: Self.etagKey) { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        // Without connection or above the limit the stored ones stay.
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else { return }
        defaults.set(Date(), forKey: Self.lastCheckKey)
        guard http.statusCode == 200, let loaded = try? Announcement.parse(data) else { return }
        defaults.set(http.value(forHTTPHeaderField: "ETag"), forKey: Self.etagKey)
        if let cache = try? JSONEncoder().encode(loaded) { defaults.set(cache, forKey: Self.cacheKey) }
        if loaded != all { all = loaded }
    }

    func markSeen(_ items: [Announcement]) {
        seen.formUnion(items.map(\.id))
        defaults.set(Array(seen), forKey: Self.seenKey)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: items.map { Self.notificationID($0) })
    }

    /// From the background refresh: one local notification per announcement. Tapping it opens the app, which
    /// shows the text. A real push would need a server and a paid Apple account.
    func checkAndNotify() async {
        await check()
        var notified = Set(defaults.array(forKey: Self.notifiedKey) as? [Int] ?? [])
        let new = unread.filter { !notified.contains($0.id) }
        guard !new.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        for item in new {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = String(String(Self.attributed(item.text).characters).prefix(200))
            content.sound = .default
            let request = UNNotificationRequest(identifier: Self.notificationID(item), content: content, trigger: nil)
            if (try? await center.add(request)) != nil { notified.insert(item.id) }
        }
        defaults.set(Array(notified), forKey: Self.notifiedKey)
    }

    private static func notificationID(_ item: Announcement) -> String { "announcement-\(item.id)" }

    static func attributed(_ markdown: String) -> AttributedString {
        (try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(markdown)
    }
}

/// Wrapper so the unread ones can drive `.sheet(item:)`.
struct AnnouncementPayload: Identifiable {
    let id = UUID()
    let items: [Announcement]
}

// MARK: Views

private struct AnnouncementCard: View {
    let item: Announcement

    private var date: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateStyle = .long
        return f.string(from: item.date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.title)
                .font(AppFont.sectionTitle)
                .foregroundStyle(.white)
            Text(date)
                .font(AppFont.caption)
                .foregroundStyle(Theme.textTertiary)
            if !item.text.isEmpty {
                Text(AnnouncementCenter.attributed(item.text))
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .tint(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.surface))
    }
}

/// Shown once per announcement.
struct AnnouncementSheet: View {
    let items: [Announcement]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    Image(systemName: "megaphone.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(Theme.accentGradient)
                    Text(items.count == 1 ? "Ankündigung" : "Ankündigungen")
                        .font(AppFont.display(28))
                        .foregroundStyle(.white)
                }
                .padding(.top, 32)
                .padding(.bottom, 16)
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(items) { AnnouncementCard(item: $0) }
                    }
                    .padding(.horizontal, Theme.screenPadding)
                }
                Button {
                    dismiss()
                } label: {
                    Text("Verstanden").frame(maxWidth: .infinity)
                }
                .buttonStyle(AccentButtonStyle())
                .padding(.horizontal, Theme.screenPadding)
                .padding(.vertical, 16)
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }
}

/// All current ones, reachable from the settings.
struct AnnouncementListView: View {
    private let center = AnnouncementCenter.shared

    var body: some View {
        ZStack {
            AppBackground()
            if center.all.isEmpty {
                Text("Gerade gibt es keine Ankündigungen.")
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(center.all) { AnnouncementCard(item: $0) }
                    }
                    .padding(Theme.screenPadding)
                }
            }
        }
        .navigationTitle("Ankündigungen")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            center.markSeen(center.all)
            await center.check(force: true)
            // Read here, so the sheet needn't show them again.
            center.markSeen(center.all)
        }
    }
}

#Preview("Ankündigung") {
    AnnouncementSheet(items: [
        Announcement(id: 1, title: "aniworld.to ist gerade gestört",
                     text: "**Was ist los?**\n• Suche und Startseite laden zeitweise nicht.\n• Deine Downloads laufen weiter.\n\nMehr dazu auf [GitHub](https://github.com/Emanschi/aniworld-ios).",
                     date: Date(), url: AppUpdateChecker.releasesPage),
    ])
}
