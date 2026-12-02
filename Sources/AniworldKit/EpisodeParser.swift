import Foundation
import SwiftSoup

/// Episode page: the language switch and the hoster list.
///
/// New layout (`#episode-links.host-bar`): `.hb-langs .hb-lang[data-track-key]` buttons and
/// `button.hb-host-item[data-play-url][data-provider-name]` items pointing to `/r?t=<token>`.
/// Legacy layout (`div.changeLanguageBox` + `li[data-link-target="/redirect/<id>"]`) is kept
/// as a fallback for existing fixtures.
enum EpisodeParser {
    /// Maps track keys (`de`, `ja+de`, `ja+en`, ...) to `StreamLanguage`.
    static func classifyTrack(_ trackKey: String) -> StreamLanguage? {
        switch trackKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "de": return .germanDub
        case "ja+de", "de-sub", "ger-sub", "gersub": return .germanSub
        case "ja+en", "en-sub", "eng-sub", "engsub": return .englishSub
        default: return nil
        }
    }

    /// Order matters: the subtitle variants also contain "german"/"deutsch"
    /// (`japanese-german.svg`, "mit Untertitel Deutsch", "Deutsch · Untertitel"),
    /// so they are tested before plain dub.
    static func classifyLanguage(_ texts: String...) -> StreamLanguage? {
        let blob = texts.filter { !$0.isEmpty }.joined(separator: " ").lowercased()
        let isSub = blob.contains("untertitel") || blob.contains("sub")
        if blob.contains("japanese-german") || blob.contains("ger-sub") || blob.contains("gersub")
            || (isSub && (blob.contains("deutsch") || blob.contains("german"))) {
            return .germanSub
        }
        if blob.contains("japanese-english") || blob.contains("eng-sub") || blob.contains("engsub")
            || blob.contains("english") || blob.contains("englisch") {
            return .englishSub
        }
        if blob.contains("german") || blob.contains("deutsch") { return .germanDub }
        return nil
    }

    /// lang-key -> language; flags that cannot be classified map to nil.
    static func parseLanguageMap(_ html: String) -> [Int: StreamLanguage?] {
        guard let doc = try? SwiftSoup.parse(html) else { return [:] }
        var map: [Int: StreamLanguage?] = [:]
        if let buttons = try? doc.select("#episode-links [data-play-url][data-language-id]") {
            for btn in buttons.array() {
                guard let key = Int((try? btn.attr("data-language-id")) ?? "") else { continue }
                let track = (try? btn.attr("data-track-key")) ?? ""
                let label = (try? btn.attr("data-language-label")) ?? ""
                let resolved: StreamLanguage? = classifyTrack(track) ?? classifyLanguage(label)
                map[key] = resolved
            }
        }
        if map.isEmpty, let imgs = try? doc.select(".changeLanguageBox img[data-lang-key]") {
            for img in imgs.array() {
                guard let key = Int((try? img.attr("data-lang-key")) ?? "") else { continue }
                map[key] = classifyLanguage((try? img.attr("src")) ?? "", (try? img.attr("alt")) ?? "",
                                            (try? img.attr("title")) ?? "")
            }
        }
        return map
    }

    static func parseHosters(_ html: String, baseURL: URL = AniworldClient.defaultBaseURL) -> [HosterLink] {
        guard let doc = try? SwiftSoup.parse(html) else { return [] }
        if let buttons = try? doc.select("#episode-links button[data-play-url], button.hb-host-item[data-play-url]"),
           !buttons.isEmpty() {
            var trackMap: [String: StreamLanguage?] = [:]
            if let langButtons = try? doc.select("#episode-links .hb-langs .hb-lang[data-track-key]") {
                for b in langButtons.array() {
                    let key = (try? b.attr("data-track-key")) ?? ""
                    guard !key.isEmpty else { continue }
                    let title = (try? b.attr("title")) ?? ""
                    let text = (try? b.text()) ?? ""
                    let resolved: StreamLanguage? = classifyTrack(key) ?? classifyLanguage(title, text)
                    trackMap[key] = resolved
                }
            }
            var out: [HosterLink] = []
            for btn in buttons.array() {
                guard let target = try? btn.attr("data-play-url"), !target.isEmpty,
                      let url = Support.absoluteURL(target, base: baseURL) else { continue }
                let providerAttr = ((try? btn.attr("data-provider-name")) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let fallbackName = ((try? btn.select(".hb-item__text").first()?.text()) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let name = providerAttr.isEmpty ? fallbackName : providerAttr
                guard !name.isEmpty else { continue }
                let track = (try? btn.attr("data-track-key")) ?? ""
                let label = (try? btn.attr("data-language-label")) ?? ""
                let key = Int((try? btn.attr("data-language-id")) ?? "") ?? 0
                let lang: StreamLanguage? = (trackMap[track] ?? nil) ?? classifyTrack(track) ?? classifyLanguage(label)
                out.append(HosterLink(name: name, language: lang, languageKey: key, redirectURL: url))
            }
            if !out.isEmpty { return out }
        }

        guard let items = try? doc.select("li[data-link-target][data-lang-key]") else { return [] }
        let langMap = parseLanguageMap(html)
        var out: [HosterLink] = []
        for li in items.array() {
            guard let target = try? li.attr("data-link-target"), target.hasPrefix("/redirect/"),
                  let key = Int((try? li.attr("data-lang-key")) ?? ""),
                  let name = try? li.select("h4").first()?.text().trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty,
                  let url = Support.absoluteURL(target, base: baseURL) else { continue }
            out.append(HosterLink(name: name, language: langMap[key] ?? nil, languageKey: key, redirectURL: url))
        }
        return out
    }
}
