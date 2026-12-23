import Foundation

// Pure Foundation code, tested on Linux via the `AniworldSyncLogic` target.

/// Decodes to nil instead of throwing, so one broken entry doesn't make a whole file unreadable.
private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

extension KeyedDecodingContainer {
    /// Array without its unreadable entries; empty if the key is missing or not an array.
    func lossyArray<T: Decodable>(_ type: T.Type, forKey key: Key) -> [T] {
        ((try? decodeIfPresent([Lossy<T>].self, forKey: key)) ?? nil)?.compactMap { $0.value } ?? []
    }

    /// Dictionary without its unreadable entries; empty if the key is missing or not an object.
    func lossyDictionary<T: Decodable>(_ type: T.Type, forKey key: Key) -> [String: T] {
        ((try? decodeIfPresent([String: Lossy<T>].self, forKey: key)) ?? nil)?.compactMapValues { $0.value } ?? [:]
    }

    /// Optional value, nil when missing or unreadable.
    func lossyValue<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }
}

/// Loads JSON files without ever losing what could not be read.
enum SafeFile {
    enum Loaded<T> {
        /// No file yet (first start).
        case missing
        case ok(T)
        /// The file exists but iOS doesn't hand it out right now (e.g. device still locked after a restart).
        /// It must not be overwritten; try again later.
        case unavailable
        /// The content is damaged. A copy was put aside at `copy` (nil if even that failed).
        case damaged(copy: URL?)
    }

    static let keepCopies = 3
    private static let marker = "-unlesbar-"

    static func load<T: Decodable>(_ type: T.Type, from url: URL, decoder: JSONDecoder = JSONDecoder(),
                                   now: Date = Date()) -> Loaded<T> {
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        guard let data = try? Data(contentsOf: url) else { return .unavailable }
        do {
            let value = try decoder.decode(T.self, from: data)
            // Entries that were skipped would be gone with the next save: keep the original once.
            if let probe = value as? LossReporting, probe.droppedEntries(comparedTo: data) {
                preserve(url, now: now)
            }
            return .ok(value)
        } catch {
            return .damaged(copy: preserve(url, now: now))
        }
    }

    /// Copies the file next to itself (`library-unlesbar-<time>.json`) and keeps the newest few copies.
    @discardableResult
    static func preserve(_ url: URL, now: Date = Date()) -> URL? {
        let base = url.deletingPathExtension().lastPathComponent
        let folder = url.deletingLastPathComponent()
        let copy = folder.appendingPathComponent("\(base)\(marker)\(Int(now.timeIntervalSince1970)).\(url.pathExtension)")
        let fm = FileManager.default
        if !fm.fileExists(atPath: copy.path) {
            do { try fm.copyItem(at: url, to: copy) } catch { return nil }
        }
        let old = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(base + marker) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .dropFirst(keepCopies)
        for file in old { try? fm.removeItem(at: file) }
        return copy
    }
}

/// Files with lossy decoding tell whether entries were skipped.
protocol LossReporting {
    /// Number of entries per key after decoding.
    var entryCounts: [String: Int] { get }
}

extension LossReporting {
    func droppedEntries(comparedTo data: Data) -> Bool {
        guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        for (key, count) in entryCounts {
            guard let value = raw[key], !(value is NSNull) else { continue }
            if let array = value as? [Any] {
                if array.count != count { return true }
            } else if let dictionary = value as? [String: Any] {
                if dictionary.count != count { return true }
            } else {
                return true
            }
        }
        return false
    }
}
