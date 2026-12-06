import MediaPlayer
import NavidromeCore

/// The Mac's Now Playing in Control Center and the keyboard's media keys,
/// through `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`. No artwork yet.
final class MacNowPlaying: NowPlayingControlling {
    var onCommand: (@MainActor (RemoteCommand) -> Void)?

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
        infoCenter.nowPlayingInfo = dictionary
        infoCenter.playbackState = info.isPlaying ? .playing : .paused
    }
}
