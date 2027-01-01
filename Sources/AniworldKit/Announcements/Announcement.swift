import Foundation

/// A message from the developer to everybody, published without an app update: an open GitHub issue with the
/// label `announcement`, written by the owner of the repo. Closing the issue withdraws it.
public struct Announcement: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: Int
    public let title: String
    /// Markdown.
    public let text: String
    public let date: Date
    public let url: URL

    public static let author = "Emanschi"
    public static let label = "announcement"
    public static let source = URL(string: "https://api.github.com/repos/Emanschi/aniworld-ios/issues?state=open&labels=announcement&creator=Emanschi&per_page=20")!
    /// Older ones are still listed in the settings but don't pop up, e.g. after a new installation.
    public static let popupAge: TimeInterval = 30 * 24 * 3600

    public init(id: Int, title: String, text: String, date: Date, url: URL) {
        self.id = id
        self.title = title
        self.text = text
        self.date = date
        self.url = url
    }

    private struct Issue: Decodable {
        struct User: Decodable { let login: String }
        struct Label: Decodable { let name: String }
        struct PullRequest: Decodable {}
        let number: Int
        let title: String
        let body: String?
        let html_url: URL
        let created_at: Date
        let user: User
        let labels: [Label]
        let pull_request: PullRequest?
    }

    /// Newest first. Checks author and label again, so nobody else can talk to all users through an issue.
    public static func parse(_ data: Data) throws -> [Announcement] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([Issue].self, from: data)
            .filter { issue in
                issue.user.login == author && issue.pull_request == nil
                    && issue.labels.contains { $0.name.lowercased() == label }
            }
            .map { Announcement(id: $0.number, title: $0.title, text: plain($0.body ?? ""), date: $0.created_at, url: $0.html_url) }
            .sorted { $0.date > $1.date }
    }

    /// Keeps links, bold and lists; drops comments and pictures, and turns headings into bold lines.
    static func plain(_ markdown: String) -> String {
        var text = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        for (pattern, replacement) in [
            (#"<!--[\s\S]*?-->"#, ""),
            (#"!\[[^\]]*\]\([^)]*\)|<img[^>]*>"#, ""),
            (#"(?m)^#{1,6}[ \t]+(.+?)[ \t]*$"#, "**$1**"),
            (#"(?m)^[ \t]*[-*][ \t]+"#, "• "),
            (#"\n{3,}"#, "\n\n"),
        ] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// What should pop up now, newest first.
    public static func unread(_ all: [Announcement], seen: Set<Int>, now: Date = Date()) -> [Announcement] {
        all.filter { !seen.contains($0.id) && now.timeIntervalSince($0.date) < popupAge }
    }
}
