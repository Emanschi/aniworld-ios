import Foundation
import MediaPlayer
import UIKit

/// Lock screen / Control Center integration (the system player UI did this before).
@MainActor
final class NowPlayingController {
    struct Handlers {
        var play: @MainActor () -> Void
        var pause: @MainActor () -> Void
        var togglePlayPause: @MainActor () -> Void
        /// Relative skip in seconds (negative = backwards).
        var skip: @MainActor (Double) -> Void
        var seek: @MainActor (Double) -> Void
        var next: @MainActor () -> Void
    }

    private let handlers: Handlers
    private var targets: [(MPRemoteCommand, Any)] = []
    private var artworkSources: [URL] = []
    /// After a failed attempt the cover is tried again, but not before this time.
    private var retryArtworkAt = Date.distantFuture
    private var artwork: MPMediaItemArtwork?
    private var artworkTask: Task<Void, Never>?
    private var isTornDown = false

    init(handlers: Handlers) {
        self.handlers = handlers
        installCommands()
    }

    private func installCommands() {
        let center = MPRemoteCommandCenter.shared()
        let h = handlers

        func register(_ command: MPRemoteCommand,
                      _ handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus) {
            command.isEnabled = true
            let token = command.addTarget(handler: handler)
            targets.append((command, token))
        }

        register(center.playCommand) { _ in
            Task { @MainActor in h.play() }
            return .success
        }
        register(center.pauseCommand) { _ in
            Task { @MainActor in h.pause() }
            return .success
        }
        register(center.togglePlayPauseCommand) { _ in
            Task { @MainActor in h.togglePlayPause() }
            return .success
        }

        center.skipForwardCommand.preferredIntervals = [10]
        register(center.skipForwardCommand) { event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
            Task { @MainActor in h.skip(interval) }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [10]
        register(center.skipBackwardCommand) { event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 10
            Task { @MainActor in h.skip(-interval) }
            return .success
        }
        register(center.changePlaybackPositionCommand) { event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = e.positionTime
            Task { @MainActor in h.seek(position) }
            return .success
        }
        register(center.nextTrackCommand) { _ in
            Task { @MainActor in h.next() }
            return .success
        }
        center.nextTrackCommand.isEnabled = false
        center.previousTrackCommand.isEnabled = false
    }

    /// Updates the info center. Cheap enough to call about once per second. `covers`: possible cover files or
    /// links, best first. `isAdvancing` false = loading: the shown time must not run ahead.
    func update(title: String, subtitle: String, duration: Double, elapsed: Double,
                rate: Float, isPlaying: Bool, isAdvancing: Bool, hasNext: Bool, covers: [URL]) {
        guard !isTornDown else { return }
        MPRemoteCommandCenter.shared().nextTrackCommand.isEnabled = hasNext

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: subtitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: max(elapsed, 0),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? (isAdvancing ? Double(rate) : 0.0001) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(rate),
        ]
        if duration.isFinite, duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if covers != artworkSources {
            artworkSources = covers
            artwork = nil
            loadArtwork(covers)
        } else if artwork == nil, Date() >= retryArtworkAt {
            loadArtwork(covers)
        }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
    }

    private func loadArtwork(_ sources: [URL]) {
        artworkTask?.cancel()
        retryArtworkAt = .distantFuture
        guard !sources.isEmpty else { return }
        artworkTask = Task { [weak self] in
            var image: UIImage?
            for url in sources where image == nil {
                guard let (data, response) = try? await URLSession.shared.data(from: url) else { continue }
                // An error page must not count as a cover.
                guard ((response as? HTTPURLResponse)?.statusCode ?? 200) < 400 else { continue }
                image = UIImage(data: data)
            }
            guard let self, !Task.isCancelled, !self.isTornDown, self.artworkSources == sources else { return }
            guard let image else {
                self.retryArtworkAt = Date().addingTimeInterval(20)
                return
            }
            let art = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            self.artwork = art
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            info[MPMediaItemPropertyArtwork] = art
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }

    func teardown() {
        guard !isTornDown else { return }
        isTornDown = true
        artworkTask?.cancel()
        for (command, token) in targets { command.removeTarget(token) }
        targets = []
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.preferredIntervals = []
        center.skipBackwardCommand.preferredIntervals = []
        center.nextTrackCommand.isEnabled = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }
}
