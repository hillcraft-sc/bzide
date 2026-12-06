import Foundation

/// What the audiobook engine needs from the server. `AudiobookshelfClient` is
/// the real one; tests use a fake.
public protocol AudiobookServing: Sendable {
    func startPlaying(_ itemID: String, clientVersion: String) async throws -> PlaySession
    func sync(session id: String, currentTime: TimeInterval, timeListened: TimeInterval, duration: TimeInterval) async throws
    func close(session id: String, currentTime: TimeInterval, timeListened: TimeInterval, duration: TimeInterval) async throws
    func uploadOfflineSession(_ session: OfflineListeningSession, clientVersion: String) async throws
    /// A track's address (no credentials in it) and the header audio requests carry.
    nonisolated func streamURL(for track: AudioTrack) -> URL?
    func streamAuthorizationHeader() async -> String
}

extension AudiobookshelfClient: AudiobookServing {}
