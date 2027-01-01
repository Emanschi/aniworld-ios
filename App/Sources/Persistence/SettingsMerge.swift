import Foundation

// Pure logic behind the sync of the app settings, tested on Linux.

/// Value of one setting as it is stored in UserDefaults.
enum SettingValue: Codable, Hashable, Sendable {
    case bool(Bool)
    case int(Int)
    case text(String)
    case list([String])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(String.self) { self = .text(v) }
        else { self = .list(try c.decode([String].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .text(let v): try c.encode(v)
        case .list(let v): try c.encode(v)
        }
    }

    /// Only to decide between two changes with the same time.
    fileprivate var order: String { String(describing: self) }
}

/// A setting with the time it was changed (last-writer-wins per key).
struct SettingEntry: Codable, Hashable, Sendable {
    var value: SettingValue
    var updatedAt: Date

    /// Set before settings were synced, so nobody knows when: gives way to every dated value.
    static let undated = Date.distantPast
}

/// Which values a synced setting may have. Anything else (e.g. from a newer app version) is ignored.
struct SyncedSetting: Sendable {
    enum Kind: Sendable {
        case bool
        case int(ClosedRange<Int>)
        /// nil = free text.
        case text([String]?)
        case list([String]?)
    }

    let key: String
    let kind: Kind

    init(_ key: String, _ kind: Kind) {
        self.key = key
        self.kind = kind
    }

    func accepts(_ value: SettingValue) -> Bool {
        switch (kind, value) {
        case (.bool, .bool): return true
        case (.int(let range), .int(let v)): return range.contains(v)
        case (.text(let allowed), .text(let v)): return allowed?.contains(v) ?? true
        case (.list(let allowed), .list(let v)): return !v.isEmpty && (allowed.map { Set(v).isSubset(of: $0) } ?? true)
        default: return false
        }
    }
}

enum SettingsMerge {
    typealias Entries = [String: SettingEntry]

    /// Dates the changes since `known`. Without `known` (first start with this version) the values are undated.
    static func track(current: [String: SettingValue], known: Entries?, now: Date) -> Entries {
        guard let known else { return current.mapValues { SettingEntry(value: $0, updatedAt: SettingEntry.undated) } }
        var out = known
        for (key, value) in current where known[key]?.value != value {
            // Always newer than the replaced value, even if that came from a device whose clock is ahead.
            let floor = known[key]?.updatedAt.addingTimeInterval(0.001) ?? SettingEntry.undated
            out[key] = SettingEntry(value: value, updatedAt: max(now, floor))
        }
        return out
    }

    /// Newest change per key. What is still undated afterwards exists nowhere else and gets `now`, so the first
    /// device to sync sets the start value and a later one doesn't override it. `complete` is false while files of
    /// other devices are still being downloaded: then it is too early for that.
    static func merge(local: Entries, remote: [Entries], settings: [SyncedSetting], now: Date,
                      complete: Bool = true) -> Entries {
        var out = local
        for (key, entry) in newest(remote, settings: settings) {
            if let own = out[key], !isNewer(entry, than: own) { continue }
            out[key] = entry
        }
        guard complete else { return out }
        return out.mapValues { $0.updatedAt == SettingEntry.undated ? SettingEntry(value: $0.value, updatedAt: now) : $0 }
    }

    /// "Andere Daten übernehmen": other devices win, whatever the time. Settings they don't have stay.
    static func adopt(local: Entries, remote: [Entries], settings: [SyncedSetting]) -> Entries {
        local.merging(newest(remote, settings: settings)) { _, theirs in theirs }
    }

    /// "Dieses Gerät behalten": local values become the newest ones.
    static func assertLocal(_ local: Entries, over remote: [Entries], now: Date) -> Entries {
        let newestRemote = remote.flatMap { $0.values.map(\.updatedAt) }.max() ?? now
        let stamp = max(now, newestRemote.addingTimeInterval(0.001))
        return local.mapValues { SettingEntry(value: $0.value, updatedAt: stamp) }
    }

    private static func newest(_ remote: [Entries], settings: [SyncedSetting]) -> Entries {
        var out: Entries = [:]
        for setting in settings {
            for entry in remote.compactMap({ $0[setting.key] }) where setting.accepts(entry.value) {
                if let best = out[setting.key], !isNewer(entry, than: best) { continue }
                out[setting.key] = entry
            }
        }
        return out
    }

    private static func isNewer(_ a: SettingEntry, than b: SettingEntry) -> Bool {
        a.updatedAt != b.updatedAt ? a.updatedAt > b.updatedAt : a.value.order > b.value.order
    }
}
