import AppKit
import MediaPlayer
import NavidromeCore

/// The Mac's Now Playing in Control Center and the keyboard's media keys,
/// through `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`. No artwork yet.
final class MacNowPlaying: NowPlayingControlling {
    var onCommand: (@MainActor (RemoteCommand) -> Void)?

    /// Fetches cover art by id; set once signed in, as it needs the server.
    var loadArtwork: ((String) async -> NSImage?)?
    private var artworkCoverID: String?
    private var artwork: MPMediaItemArtwork?
    private var artworkTask: Task<Void, Never>?
    private let infoCenter = MPNowPlayingInfoCenter.default()
    private let commandCenter = MPRemoteCommandCenter.shared()

    init() {
        register(commandCenter.playCommand, as: .play)
        register(commandCenter.pauseCommand, as: .pause)
        register(commandCenter.togglePlayPauseCommand, as: .togglePlayPause)
        register(commandCenter.nextTrackCommand, as: .next)
        register(commandCenter.previousTrackCommand, as: .previous)
        commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor in self?.onCommand?(.seek(to: position)) }
            return .success
        }
    }

    /// The system calls handlers on its own queue, so they only hop to the main actor.
    private func register(_ command: MPRemoteCommand, as remote: RemoteCommand) {
        command.addTarget { [weak self] _ in
            Task { @MainActor in self?.onCommand?(remote) }
            return .success
        }
    }

    func update(_ info: NowPlayingInfo?) {
        guard let info else {
            infoCenter.nowPlayingInfo = nil
            infoCenter.playbackState = .stopped
            artworkTask?.cancel()
            artworkCoverID = nil
            artwork = nil
            return
        }
        commandCenter.nextTrackCommand.isEnabled = info.hasNext
        commandCenter.changePlaybackPositionCommand.isEnabled = !info.isLiveStream
        var dictionary: [String: Any] = [
            MPMediaItemPropertyTitle: info.title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: info.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: info.isPlaying ? info.rate : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
        ]
        if let artist = info.artist { dictionary[MPMediaItemPropertyArtist] = artist }
        if let album = info.album { dictionary[MPMediaItemPropertyAlbumTitle] = album }
        if let duration = info.duration { dictionary[MPMediaItemPropertyPlaybackDuration] = duration }
        if info.coverArtID == artworkCoverID {
            dictionary[MPMediaItemPropertyArtwork] = artwork
        } else {
            fetchArtwork(for: info.coverArtID)
        }
        infoCenter.nowPlayingInfo = dictionary
        infoCenter.playbackState = info.isPlaying ? .playing : .paused
    }

    private func fetchArtwork(for coverID: String?) {
        artworkTask?.cancel()
        artworkCoverID = coverID
        artwork = nil
        guard let coverID, let loadArtwork else { return }
        artworkTask = Task { [weak self] in
            guard let image = await loadArtwork(coverID), !Task.isCancelled else { return }
            self?.artworkLoaded(image, for: coverID)
        }
    }

    private func artworkLoaded(_ image: NSImage, for coverID: String) {
        // The track may have changed while the image was loading.
        guard coverID == artworkCoverID, var dictionary = infoCenter.nowPlayingInfo else { return }
        let artwork = Self.makeArtwork(image)
        self.artwork = artwork
        dictionary[MPMediaItemPropertyArtwork] = artwork
        infoCenter.nowPlayingInfo = dictionary
    }

    /// MediaPlayer calls the artwork closure on its own queue, and this target
    /// defaults to main-actor isolation, so it's built in a nonisolated function
    /// (see .claude/CLAUDE.md) to stay callable anywhere.
    nonisolated private static func makeArtwork(_ image: NSImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
