import Foundation
import UIKit
import AniworldKit

/// Covers of series with downloaded episodes, kept on disk (`Application Support/Downloads/Covers`)
/// so the series page, favorites and "Weiterschauen" still show them without a connection.
final class OfflineCoverStore: @unchecked Sendable {
    static let shared = OfflineCoverStore()

    private let lock = NSLock()
    /// File names present in the directory; read lazily once, then kept up to date.
    private var known: Set<String>?

    private var directory: URL {
        DownloadPaths.directory.appendingPathComponent("Covers", isDirectory: true)
    }

    private static func fileName(_ slug: String) -> String { DownloadPaths.safeName(slug) + ".jpg" }

    /// Local cover file of the series, if one was saved.
    func fileURL(for slug: String) -> URL? {
        let name = Self.fileName(slug)
        lock.lock(); defer { lock.unlock() }
        if known == nil {
            known = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
        }
        return known?.contains(name) == true ? directory.appendingPathComponent(name) : nil
    }

    /// Downloads and stores the cover unless it is already there. Falls back to the cover link of the
    /// series page when the stored link no longer works (old links from before the site redesign).
    func save(_ series: SeriesSummary, service: AniworldService) async {
        if fileURL(for: series.slug) != nil { return }
        var data: Data?
        if let url = series.coverURL { data = await Self.jpegData(from: url) }
        if data == nil, let fresh = await CoverProvider.shared.coverURL(slug: series.slug, service: service),
           fresh != series.coverURL {
            data = await Self.jpegData(from: fresh)
        }
        guard let data else { return }
        let dir = directory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = Self.fileName(series.slug)
        guard (try? data.write(to: dir.appendingPathComponent(name), options: [.atomic])) != nil else { return }
        lock.lock()
        known?.insert(name)
        lock.unlock()
    }

    func remove(slug: String) {
        let name = Self.fileName(slug)
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        lock.lock()
        known?.remove(name)
        lock.unlock()
    }

    private static func jpegData(from url: URL) async -> Data? {
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              ((response as? HTTPURLResponse)?.statusCode ?? 200) < 400,
              let image = UIImage(data: data) else { return nil }
        return image.jpegData(compressionQuality: 0.85)
    }
}
