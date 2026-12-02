import Foundation
import SwiftSoup

enum Support {
    /// Resolves a (possibly relative) link against `base`.
    static func absoluteURL(_ link: String, base: URL) -> URL? {
        URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: base)?.absoluteURL
    }

    /// The path of a relative or absolute link, without query/fragment.
    static func path(of href: String) -> String {
        if href.hasPrefix("/") {
            return href.split(whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init) ?? href
        }
        return URL(string: href)?.path ?? href
    }

    /// Strips tags (e.g. the `<em>` search highlight) and decodes HTML entities.
    static func cleanHTMLText(_ text: String) -> String {
        let stripped = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let decoded = (try? Parser.unescapeEntities(stripped, false)) ?? stripped
        return decoded.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Lazy-loaded image source; skips the 1x1 `data:` placeholder.
    static func imageSource(_ img: Element?) -> String? {
        guard let img else { return nil }
        for attr in ["data-src", "src"] {
            if let value = try? img.attr(attr), !value.isEmpty, !value.hasPrefix("data:") { return value }
        }
        return nil
    }

    /// `scheme://host[:port]` of a URL.
    static func origin(of url: URL) -> String {
        guard let scheme = url.scheme, let host = url.host else { return "" }
        if let port = url.port { return "\(scheme)://\(host):\(port)" }
        return "\(scheme)://\(host)"
    }

    /// Extracts the series slug when `link` is a series root (`/anime/<slug>` or legacy
    /// `/anime/stream/<slug>`), rejecting episode/season subpaths and non-series routes.
    static func seriesSlug(_ link: String) -> String? {
        let parts = path(of: link).split(separator: "/").map(String.init)
        if parts.count == 2 && parts[0] == "anime" && parts[1] != "stream" { return parts[1] }
        if parts.count == 3 && parts[0] == "anime" && parts[1] == "stream" { return parts[2] }
        return nil
    }

    /// Rewrites legacy `/anime/stream/...` and `/filme/film-<n>` URLs (e.g. stored in user
    /// libraries or downloads) to the current `/anime/<slug>/staffel-<n>/episode-<m>` paths.
    static func normalizeLegacyURL(_ url: URL, baseURL: URL) -> URL {
        guard let host = url.host?.lowercased(), let baseHost = baseURL.host?.lowercased(),
              host == baseHost else { return url }
        var parts = url.path.split(separator: "/").map(String.init)
        guard parts.count >= 2, parts[0] == "anime" else { return url }
        if parts.count >= 3, parts[1] == "stream" { parts.remove(at: 1) }
        if parts.count >= 3, parts[2] == "filme" {
            parts[2] = "staffel-0"
            if parts.count >= 4, let m = match("^film-(\\d+)$", in: parts[3]) {
                parts[3] = "episode-\(m[1])"
            }
        }
        let normalizedPath = "/" + parts.joined(separator: "/")
        return absoluteURL(normalizedPath, base: baseURL) ?? url
    }

    /// Appends `?format=jpg` to `/media/images/...` URLs when no format query is set,
    /// because the server returns AVIF by default without it.
    static func jpgMediaURL(_ link: String, base: URL) -> URL? {
        guard let url = absoluteURL(link, base: base) else { return nil }
        guard url.path.hasPrefix("/media/images/"),
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let items = comps.queryItems ?? []
        if !items.contains(where: { $0.name == "format" }) {
            comps.queryItems = items + [URLQueryItem(name: "format", value: "jpg")]
        }
        return comps.url ?? url
    }

    /// Capture groups (index 0 = whole match) of the first regex match, or nil.
    static func match(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: text).map { String(text[$0]) } ?? ""
        }
    }
}
