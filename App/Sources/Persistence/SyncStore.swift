import Foundation

/// Snapshots of the other devices.
struct SyncRead: Sendable {
    var snapshots: [SyncSnapshot] = []
    /// Files that are still iCloud placeholders (download was requested).
    var pendingDownloads = 0
    /// Files that are there but could not be loaded or understood.
    var unreadable = 0

    /// Only then it is known what the other devices have.
    var isComplete: Bool { pendingDownloads == 0 && unreadable == 0 }
}

/// Where the sync files live: `<folder>/.aniworld-sync/devices/<deviceID>.json`, the same layout and format
/// as the Android app, so both can share one place.
protocol SyncStore: Sendable {
    func readRemote(ownDeviceID: String) async throws -> SyncRead
    func write(_ snapshot: SyncSnapshot) async throws
}

enum SyncLayout {
    static let folderName = ".aniworld-sync"
    static let devices = "devices"
}
