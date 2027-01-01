import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Access to a WebDAV storage. Everything but the password may be stored in plain text.
struct WebDavAccount: Equatable, Sendable, CustomStringConvertible {
    var url: String
    var user: String
    var password: String
    var folder: String

    var host: String { URL(string: url)?.host ?? url }
    /// Never the password.
    var description: String { "WebDavAccount(\(host))" }
}

/// An error with a text for the user.
struct WebDavError: LocalizedError, CustomNSError, Equatable {
    var message: String
    var status: Int?

    var errorDescription: String? { message }
    // "Fehler melden" shows only these two, never the address.
    static var errorDomain: String { "WebDAV" }
    var errorCode: Int { status ?? 0 }
}

/// Sync files on a WebDAV storage such as Nextcloud (counterpart of `WebDavStore.kt` of the Android app).
struct WebDavStore: SyncStore {
    private let account: WebDavAccount
    private let session: URLSession
    private let base: URL
    private let devicesPath: [String]

    /// - Parameter allowHTTP: only for tests, the password would travel unencrypted.
    init(account: WebDavAccount, allowHTTP: Bool = false, session: URLSession = WebDavStore.defaultSession) throws {
        self.account = account
        base = try Self.parse(account.url, allowHTTP: allowHTTP)
        var path = account.folder.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        if path.last != SyncLayout.folderName { path.append(SyncLayout.folderName) }
        devicesPath = path + [SyncLayout.devices]
        self.session = session
    }

    static let defaultSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 90
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldSetCookies = false
        return URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
    }()

    /// A redirected PUT would become a GET, and the password might end up somewhere else.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    // MARK: Setup

    /// Checks the login and finds the right address of a Nextcloud/ownCloud, even if only the one from the browser was
    /// entered. Returns the account with that address.
    func connect() async throws -> WebDavAccount {
        var candidates = [base]
        let segments = base.pathComponents.filter { $0 != "/" }
        if !segments.contains("remote.php") {
            // ".../index.php/apps/files" is what the browser shows.
            let site = segments.prefix { !["index.php", "apps", "login"].contains($0) }
            var root = URLComponents(url: base, resolvingAgainstBaseURL: false)
            root?.percentEncodedPath = "/"
            if let root = root?.url.map({ Self.directory($0, Array(site)) }) {
                candidates.append(Self.directory(root, ["remote.php", "dav", "files", account.user]))
                candidates.append(Self.directory(root, ["remote.php", "webdav"]))
            }
        }
        var failure: WebDavError?
        for url in candidates {
            do {
                _ = try await list(url)
                var found = account
                found.url = url.absoluteString
                return found
            } catch let error as WebDavError {
                // The most helpful error: a wrong login before "no WebDAV here".
                if failure == nil || error.status == 401 { failure = error }
                // More tries with a wrong password would only get the user locked out.
                if error.status == 401, url.path.contains("remote.php") { break }
            }
        }
        throw failure ?? WebDavError(message: Self.noWebDav)
    }

    // MARK: SyncStore

    func readRemote(ownDeviceID: String) async throws -> SyncRead {
        let devices = Self.directory(base, devicesPath)
        let names: [String]
        do {
            names = try await list(devices)
        } catch let error as WebDavError where error.status == 404 || error.status == 409 {
            // Never synced: the folder is created with the first write.
            return SyncRead()
        }
        var result = SyncRead()
        for name in names where !name.hasPrefix(".") && name.hasSuffix(".json") && name != ownDeviceID + ".json" {
            let data: Data
            do {
                data = try await request("GET", devices.appendingPathComponent(name, isDirectory: false)).0
            } catch let error as WebDavError {
                if error.status != 404 { result.unreadable += 1 }
                continue
            }
            guard let snapshot = try? JSONDecoder().decode(SyncSnapshot.self, from: data) else {
                result.unreadable += 1
                continue
            }
            // Files written by a newer schema are ignored rather than half-understood.
            guard snapshot.schemaVersion <= SyncSnapshot.currentSchemaVersion, snapshot.deviceID != ownDeviceID else { continue }
            result.snapshots.append(snapshot)
        }
        return result
    }

    func write(_ snapshot: SyncSnapshot) async throws {
        let data = try JSONEncoder().encode(snapshot)
        let target = Self.directory(base, devicesPath).appendingPathComponent(snapshot.deviceID + ".json", isDirectory: false)
        let type = ["Content-Type": "application/json; charset=utf-8"]
        do {
            _ = try await request("PUT", target, body: data, headers: type)
        } catch let error as WebDavError where [403, 404, 409].contains(error.status) {
            try await createFolders()
            _ = try await request("PUT", target, body: data, headers: type)
        }
    }

    private func createFolders() async throws {
        for count in 1...devicesPath.count {
            do {
                _ = try await request("MKCOL", Self.directory(base, Array(devicesPath.prefix(count))))
            } catch let error as WebDavError where error.status == 405 {
                continue // exists already
            }
        }
    }

    // MARK: Requests

    /// Names of the files (not folders) directly in `url`.
    private func list(_ url: URL) async throws -> [String] {
        let body = #"<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/></d:prop></d:propfind>"#
        let (data, status) = try await request("PROPFIND", url, body: Data(body.utf8),
                                               headers: ["Depth": "1", "Content-Type": "application/xml; charset=utf-8"])
        guard status == 207 else { throw WebDavError(message: Self.noWebDav, status: status) }
        return MultistatusParser.files(in: data).compactMap { URL(string: $0, relativeTo: url)?.lastPathComponent }
            .filter { !$0.contains("/") }
    }

    private func request(_ method: String, _ url: URL, body: Data? = nil,
                         headers: [String: String] = [:]) async throws -> (Data, Int) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("Basic " + Data("\(account.user):\(account.password)".utf8).base64EncodedString(),
                         forHTTPHeaderField: "Authorization")
        request.setValue("AniWorld-Sync", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw WebDavError(message: Self.message(status), status: status) }
        return (data, status)
    }

    private static let noWebDav = "Unter dieser Adresse antwortet kein WebDAV-Speicher."

    private static func message(_ status: Int) -> String {
        switch status {
        case 300..<400: "Die Adresse leitet weiter. Trage die endgültige WebDAV-Adresse ein."
        case 401: "Benutzername oder App-Passwort stimmt nicht."
        case 403: "Der Speicher erlaubt hier keinen Zugriff."
        case 404, 405, 501: noWebDav
        case 423: "Die Sync-Datei ist gerade gesperrt. Versuche es später noch einmal."
        case 429: "Der Speicher meldet zu viele Anfragen. Versuche es später noch einmal."
        case 507: "Der Online-Speicher ist voll."
        default: "Der Online-Speicher antwortet mit Fehler \(status)."
        }
    }

    // MARK: Addresses

    private static func parse(_ address: String, allowHTTP: Bool) throws -> URL {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: trimmed.contains("://") ? trimmed : "https://" + trimmed),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme), parts.host?.isEmpty == false
        else { throw WebDavError(message: "Diese Adresse ist ungültig.") }
        guard scheme == "https" || allowHTTP else {
            throw WebDavError(message: "Die Adresse muss mit https:// beginnen, sonst ginge dein Passwort unverschlüsselt durchs Netz.")
        }
        parts.user = nil
        parts.password = nil
        parts.query = nil
        parts.fragment = nil
        if !parts.percentEncodedPath.hasSuffix("/") { parts.percentEncodedPath += "/" }
        guard let url = parts.url else { throw WebDavError(message: "Diese Adresse ist ungültig.") }
        return url
    }

    private static func directory(_ url: URL, _ names: [String]) -> URL {
        names.reduce(url) { $0.appendingPathComponent($1, isDirectory: true) }
    }
}

/// Reads the answer to PROPFIND. Prefixes such as "d:" differ between servers.
private final class MultistatusParser: NSObject, XMLParserDelegate {
    private var files: [String] = []
    private var href = ""
    private var isFolder = false
    private var inHref = false

    static func files(in data: Data) -> [String] {
        let reader = MultistatusParser()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.files
    }

    private func local(_ name: String) -> String {
        (name.split(separator: ":").last.map(String.init) ?? name).lowercased()
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        switch local(name) {
        case "response":
            href = ""
            isFolder = false
        case "href": inHref = href.isEmpty
        case "collection": isFolder = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inHref { href += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch local(name) {
        case "href": inHref = false
        case "response":
            let address = href.trimmingCharacters(in: .whitespacesAndNewlines)
            if !isFolder, !address.isEmpty { files.append(address) }
        default: break
        }
    }
}
