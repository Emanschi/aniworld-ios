import Foundation

/// One step the app took, e.g. "Suche gestartet" or "Suche fehlgeschlagen" with "HTTP 404 · aniworld.to/api/…".
public struct LoggedEvent: Codable, Equatable, Sendable {
    public var date: Date
    public var text: String
    public var detail: String?
    public var isError: Bool
    /// How often the same thing happened in a row.
    public var count: Int
}

/// The last steps and errors, only on this device, for a report the user sends themself ("Fehler melden").
///
/// The app never sends this anywhere. What a user watches, searches or who they are must not get in here:
/// the step is a `StaticString`, so text put together at runtime (titles, search terms) doesn't even compile,
/// and errors are reduced by `summary(of:)`.
public final class EventLog: @unchecked Sendable {
    public static let shared = EventLog(url: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("ereignisse.json"))

    static let capacity = 100
    static let maxAge: TimeInterval = 7 * 24 * 3600

    private let url: URL?
    private let lock = NSLock()
    private var stored: [LoggedEvent]
    private let writer = DispatchQueue(label: "eventlog", qos: .utility)

    init(url: URL?) {
        self.url = url
        stored = url.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([LoggedEvent].self, from: $0) } ?? []
    }

    public func add(_ step: StaticString, hoster: String? = nil) {
        append(step, detail: hoster.map(Self.hosterName), isError: false)
    }

    public func add(_ step: StaticString, error: Error?, hoster: String? = nil) {
        if let error, Self.isCancellation(error) { return }
        let parts = [hoster.map(Self.hosterName), error.map(Self.summary(of:))].compactMap { $0 }
        append(step, detail: parts.isEmpty ? nil : parts.joined(separator: " · "), isError: true)
    }

    public var events: [LoggedEvent] {
        lock.lock(); defer { lock.unlock() }
        return stored
    }

    public func clear() {
        lock.lock(); defer { lock.unlock() }
        stored = []
        save()
    }

    private func append(_ step: StaticString, detail: String?, isError: Bool, now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        let text = "\(step)"
        if let last = stored.last, last.text == text, last.detail == detail, last.isError == isError {
            stored[stored.count - 1].count += 1
            stored[stored.count - 1].date = now
        } else {
            stored.append(LoggedEvent(date: now, text: text, detail: detail, isError: isError, count: 1))
        }
        stored.removeAll { now.timeIntervalSince($0.date) > Self.maxAge }
        if stored.count > Self.capacity { stored.removeFirst(stored.count - Self.capacity) }
        save()
    }

    /// Called with the lock held, so the snapshots reach the writer in order.
    private func save() {
        guard let url else { return }
        let snapshot = stored
        writer.async { try? JSONEncoder().encode(snapshot).write(to: url, options: .atomic) }
    }

    /// Waits until everything is written.
    func flush() { writer.sync {} }

    // MARK: Reducing errors to what is safe to share

    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let error = error as? AniworldError { return error == .cancelled }
        return (error as? URLError)?.code == .cancelled
    }

    /// Kind of error, status and which kind of page; never a series, a search term or a system text
    /// (those can contain file names).
    static func summary(of error: Error) -> String {
        if let error = error as? AniworldError {
            switch error {
            case .http(let status, let url): return "HTTP \(status) · \(address(url))"
            case .cloudflareChallenge(let url): return "Sicherheitsprüfung · \(address(url))"
            case .parsing(let text): return "Seite nicht lesbar · \(clean(text))"
            case .noPlayableStream: return "Kein abspielbarer Stream"
            case .cancelled: return "Abgebrochen"
            }
        }
        if let error = error as? URLError { return "Netzwerkfehler \(error.code.rawValue)" }
        let error = error as NSError
        var text = "\(error.domain) \(error.code)"
        if let cause = error.userInfo[NSUnderlyingErrorKey] as? NSError { text += ", \(cause.domain) \(cause.code)" }
        return clean(text)
    }

    /// Parts of addresses that say which kind of page it is; everything else could name a series.
    private static let knownPathParts: Set<String> = [
        "anime", "animes", "stream", "api", "search", "suggest", "calendar", "genre", "suche", "login", "redirect", "account",
    ]

    static func address(_ url: URL) -> String {
        let parts = url.path.split(separator: "/").map { knownPathParts.contains(String($0)) ? String($0) : "…" }
        return clean(url.host ?? "") + "/" + parts.joined(separator: "/")
    }

    static func hosterName(_ name: String) -> String {
        String(name.filter { $0.isLetter || $0.isNumber }.prefix(20))
    }

    /// Page titles and error domains come from outside: no addresses, mails, IPs or tokens.
    static func clean(_ text: String) -> String {
        var text = text
        for (pattern, replacement) in [
            (#"[A-Za-z][A-Za-z0-9+.-]*://\S+"#, "<Adresse>"),
            (#"\S+@\S+"#, "<Mail>"),
            (#"\b\d{1,3}(\.\d{1,3}){3}\b"#, "<IP>"),
            (#"[0-9A-Fa-f]{0,4}(:[0-9A-Fa-f]{0,4}){2,7}"#, "<IP>"),
            (#"[A-Za-z0-9_-]{32,}"#, "<…>"),
            (#"[`\s]+"#, " "),
        ] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return String(text.prefix(120))
    }
}

/// The text behind "Fehler melden". What the screen shows is exactly what the link carries.
public struct ErrorReport: Equatable, Sendable {
    public var text: String
    public var issueURL: URL

    private static let newIssue = "https://github.com/Emanschi/aniworld-ios/issues/new"
    /// GitHub answers with an error for addresses above about 8000 characters.
    static let maxURLLength = 7000

    /// - Parameter environment: lines such as "App 0.6.2 (1)" and "iOS 18.1, iPhone".
    public init(events: [LoggedEvent], environment: [String], now: Date = Date()) {
        let lines = events.map { Self.line($0, now: now) }
        var skipped = 0
        while true {
            // The newest steps matter most, so the oldest go first.
            let text = (environment + [""] + (lines.isEmpty ? ["Noch keine Ereignisse"] : Array(lines.dropFirst(skipped))))
                .joined(separator: "\n")
            let url = Self.url(title: Self.title(events), text: text)
            if url.absoluteString.count <= Self.maxURLLength || skipped >= lines.count {
                self.text = text
                issueURL = url
                return
            }
            skipped += 1
        }
    }

    private static func title(_ events: [LoggedEvent]) -> String {
        events.last { $0.isError }.map { "Fehler: \($0.text)" } ?? "Fehler: "
    }

    private static func line(_ event: LoggedEvent, now: Date) -> String {
        var line = "\(age(now.timeIntervalSince(event.date))) \(event.isError ? "✗" : "·") \(event.text)"
        if let detail = event.detail { line += " (\(detail))" }
        if event.count > 1 { line += " ×\(event.count)" }
        return line
    }

    /// Only how long ago; the time of day is nobody's business.
    static func age(_ seconds: TimeInterval) -> String {
        let seconds = max(0, Int(seconds))
        switch seconds {
        case ..<60: return "vor \(seconds) s"
        case ..<3600: return "vor \(seconds / 60) min"
        case ..<86400: return "vor \(seconds / 3600) h"
        default: return "vor \(seconds / 86400) T"
        }
    }

    private static func url(title: String, text: String) -> URL {
        let body = """
        **Was ist passiert?**


        **Was hast du davor gemacht?**


        **Bericht der App**
        ```
        \(text)
        ```
        """
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        func encode(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        return URL(string: "\(newIssue)?title=\(encode(title))&body=\(encode(body))") ?? URL(string: newIssue)!
    }
}
