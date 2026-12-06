import Foundation
@testable import NavidromeCore

/// Records what the engine tells the server, and fails on request.
actor FakeAudiobookServer: AudiobookServing {
    struct Report: Equatable {
        var session: String
        var currentTime: TimeInterval
        var timeListened: TimeInterval
    }

    private(set) var startedItems: [String] = []
    private(set) var syncs: [Report] = []
    private(set) var closes: [Report] = []
    private(set) var uploads: [OfflineListeningSession] = []
    /// Off: every call fails as if the server couldn't be reached.
    var isReachable = true
    /// The next sync fails with this, once.
    var nextSyncError: AudiobookshelfError?
    private var sessionCount = 0

    func setReachable(_ reachable: Bool) { isReachable = reachable }
    func failNextSync(with error: AudiobookshelfError) { nextSyncError = error }

    func startPlaying(_ itemID: String, clientVersion: String) async throws -> PlaySession {
        guard isReachable else { throw AudiobookshelfError.network(.notConnectedToInternet) }
        sessionCount += 1
        startedItems.append(itemID)
        return PlaySession(id: "session-\(sessionCount)", itemID: itemID, title: "", author: nil, tracks: [], chapters: [], currentTime: 0, duration: 0)
    }

    func sync(session id: String, currentTime: TimeInterval, timeListened: TimeInterval, duration: TimeInterval) async throws {
        guard isReachable else { throw AudiobookshelfError.network(.notConnectedToInternet) }
        if let error = nextSyncError {
            nextSyncError = nil
            throw error
        }
        syncs.append(Report(session: id, currentTime: currentTime, timeListened: timeListened))
    }

    func close(session id: String, currentTime: TimeInterval, timeListened: TimeInterval, duration: TimeInterval) async throws {
        guard isReachable else { throw AudiobookshelfError.network(.notConnectedToInternet) }
        closes.append(Report(session: id, currentTime: currentTime, timeListened: timeListened))
    }

    func uploadOfflineSession(_ session: OfflineListeningSession, clientVersion: String) async throws {
        guard isReachable else { throw AudiobookshelfError.network(.notConnectedToInternet) }
        uploads.append(session)
    }

    nonisolated func streamURL(for track: AudioTrack) -> URL? {
        URL(string: "https://books.example.test" + track.contentPath)
    }

    func streamAuthorizationHeader() async -> String { "Bearer stream-token" }
}
