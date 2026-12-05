import Foundation
import AniworldKit

/// Bookmark of the user-picked download folder. Separate from the sync folder bookmark on purpose.
/// It lives in the app container, so it is lost when the app is reinstalled; the folder itself is not.
enum DownloadFolderBookmark {
    private static let key = "downloads.folderBookmark"

    static var isStored: Bool {
        UserDefaults.standard.data(forKey: key) != nil
    }

    /// Stores a bookmark for `url` (a URL returned by the document picker).
    static func save(_ url: URL) throws {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Resolves the stored bookmark; refreshes it when stale. Returns nil if none/unresolvable.
    static func resolve() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [],
                                 relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale { try? save(url) }
        return url
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

enum DownloadFolderError: LocalizedError {
    case notFound
    case iCloud
    case notWritable

    var errorDescription: String? {
        switch self {
        case .notFound: return "Der Download-Ordner ist nicht mehr erreichbar. Bitte wähle ihn erneut."
        case .iCloud: return "Bitte wähle einen Ordner unter „Auf meinem iPhone“ bzw. „Auf meinem iPad“, nicht in iCloud Drive."
        case .notWritable: return "In diesem Ordner kann die App nichts speichern. Bitte wähle einen anderen Ordner."
        }
    }
}

/// All blocking file IO of the download folder. Call from a background task for anything big.
///
/// Layout inside the picked folder (fixed, so every app instance finds the same data):
///
///     AniWorld Downloads/
///       <series-slug>/
///         <episode-id>.mp4 | <episode-id>.movpkg   the media (movpkg = HLS package)
///         <episode-id>.json                         manifest with everything needed to list / play it
enum DownloadFolderIO {
    static let folderName = "AniWorld Downloads"
    static let currentSchemaVersion = 1

    /// Metadata stored next to every download so the list can be rebuilt from the folder alone.
    struct Manifest: Codable {
        var schemaVersion: Int
        var id: String
        var series: SeriesSummary
        var episode: EpisodeRef
        var language: StreamLanguage?
        var hoster: String
        var fileName: String
        var kind: DownloadKind
        var sizeBytes: Int64
        var createdAt: Date
        var isCompressed: Bool
        var compressionLabel: String?
    }

    /// True for iCloud Drive locations (downloads must stay local).
    static func isCloudLocation(_ url: URL) -> Bool {
        let path = url.path
        if path.contains("com~apple~CloudDocs") || path.contains("/Mobile Documents/") { return true }
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey])
        return values?.isUbiquitousItem == true
    }

    /// `<picked>/AniWorld Downloads`, created if needed. Caller must hold security-scoped access.
    static func rootDirectory(for picked: URL) throws -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: picked.path) else { throw DownloadFolderError.notFound }
        let root = picked.lastPathComponent == folderName
            ? picked
            : picked.appendingPathComponent(folderName, isDirectory: true)
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
        } catch {
            throw DownloadFolderError.notWritable
        }
        return root
    }

    private static func manifestURL(forMedia media: URL) -> URL {
        media.deletingPathExtension().appendingPathExtension("json")
    }

    /// Moves the media of `record` (currently at `source`) into the folder and writes its manifest.
    /// Returns the record pointing into the folder, or nil if the move failed (source stays untouched then).
    static func store(record: DownloadRecord, source: URL, root: URL) -> DownloadRecord? {
        let fm = FileManager.default
        let seriesDir = root.appendingPathComponent(DownloadPaths.safeName(record.series.slug), isDirectory: true)
        let ext: String
        if source.pathExtension.isEmpty {
            ext = record.kind == .hls ? "movpkg" : "mp4"
        } else {
            ext = source.pathExtension
        }
        let fileName = DownloadPaths.safeName(record.id) + "." + ext
        let destination = seriesDir.appendingPathComponent(fileName)
        do {
            try fm.createDirectory(at: seriesDir, withIntermediateDirectories: true)
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.moveItem(at: source, to: destination)
        } catch {
            return nil
        }
        var stored = record
        stored.relativePath = seriesDir.lastPathComponent + "/" + fileName
        stored.inFolder = true
        let manifest = Manifest(
            schemaVersion: currentSchemaVersion, id: stored.id, series: stored.series, episode: stored.episode,
            language: stored.language, hoster: stored.hoster, fileName: fileName, kind: stored.kind,
            sizeBytes: stored.sizeBytes, createdAt: stored.createdAt, isCompressed: stored.isCompressed ?? false,
            compressionLabel: stored.compressionLabel)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(manifest) {
            try? data.write(to: manifestURL(forMedia: destination), options: [.atomic])
        }
        return stored
    }

    /// Deletes media and manifest of a folder record (and the series directory when it became empty).
    static func removeFiles(of record: DownloadRecord, root: URL) {
        let fm = FileManager.default
        let media = root.appendingPathComponent(record.relativePath)
        try? fm.removeItem(at: media)
        try? fm.removeItem(at: manifestURL(forMedia: media))
        let dir = media.deletingLastPathComponent()
        guard dir.standardizedFileURL.path != root.standardizedFileURL.path else { return }
        if let rest = try? fm.contentsOfDirectory(atPath: dir.path), rest.isEmpty {
            try? fm.removeItem(at: dir)
        }
    }

    /// Reads all manifests below `root` and returns the downloads whose media file still exists.
    static func scan(root: URL) -> [DownloadRecord] {
        let fm = FileManager.default
        guard let seriesDirs = try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var result: [DownloadRecord] = []
        for dir in seriesDirs {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: dir.path, isDirectory: &isDirectory), isDirectory.boolValue,
                  let files = try? fm.contentsOfDirectory(
                    at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for file in files where file.pathExtension.lowercased() == "json" {
                guard let data = try? Data(contentsOf: file),
                      let manifest = try? decoder.decode(Manifest.self, from: data),
                      manifest.schemaVersion <= currentSchemaVersion,
                      !manifest.fileName.isEmpty, !manifest.fileName.contains("/"),
                      manifest.fileName != ".", manifest.fileName != ".." else { continue }
                let media = dir.appendingPathComponent(manifest.fileName)
                guard fm.fileExists(atPath: media.path) else { continue }
                result.append(DownloadRecord(
                    id: manifest.id, series: manifest.series, episode: manifest.episode,
                    language: manifest.language, hoster: manifest.hoster,
                    relativePath: dir.lastPathComponent + "/" + manifest.fileName,
                    kind: manifest.kind, sizeBytes: manifest.sizeBytes, createdAt: manifest.createdAt,
                    isCompressed: manifest.isCompressed, compressionLabel: manifest.compressionLabel,
                    inFolder: true))
            }
        }
        return result
    }
}

/// State of the download folder as the UI needs it.
enum DownloadFolderState: Equatable {
    case notChosen
    case ready
    /// A folder was chosen but cannot be accessed right now (deleted, stale bookmark, ...).
    case unavailable
}
