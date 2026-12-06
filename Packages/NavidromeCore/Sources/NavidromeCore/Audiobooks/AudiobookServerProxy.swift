import Foundation
import Synchronization

/// The server the audiobook engine talks to, following whichever Audiobookshelf
/// connection is current: the engine lives for the whole app, but signing in,
/// out or to another server swaps the client underneath it. With none
/// connected every call fails as "not signed in", so a book can't play.
public final class AudiobookServerProxy: AudiobookServing {
    private let current = Mutex<AudiobookshelfClient?>(nil)

    public init() {}

    public func use(_ client: AudiobookshelfClient?) {
        current.withLock { $0 = client }
    }

    private func client() throws -> AudiobookshelfClient {
        guard let client = current.withLock({ $0 }) else { throw AudiobookshelfError.unauthorized }
        return client
    }

    public func startPlaying(_ itemID: String, clientVersion: String) async throws -> PlaySession {
        try await client().startPlaying(itemID, clientVersion: clientVersion)
    }

    public func sync(session id: String, currentTime: TimeInterval, timeListened: TimeInterval, duration: TimeInterval) async throws {
        try await client().sync(session: id, currentTime: currentTime, timeListened: timeListened, duration: duration)
    }

    public func close(session id: String, currentTime: TimeInterval, timeListened: TimeInterval, duration: TimeInterval) async throws {
        try await client().close(session: id, currentTime: currentTime, timeListened: timeListened, duration: duration)
    }

    public func uploadOfflineSession(_ session: OfflineListeningSession, clientVersion: String) async throws {
        try await client().uploadOfflineSession(session, clientVersion: clientVersion)
    }

    public nonisolated func streamURL(for track: AudioTrack) -> URL? {
        current.withLock { $0 }?.streamURL(for: track)
    }

    public func streamAuthorizationHeader() async -> String {
        guard let client = current.withLock({ $0 }) else { return "" }
        return await client.streamAuthorizationHeader()
    }
}

/// One book's details, for its screen.
@MainActor
@Observable
public final class AudiobookDetailModel {
    public private(set) var state: LoadState<Book> = .loading

    @ObservationIgnored private let client: AudiobookshelfClient
    @ObservationIgnored private let itemID: String
    /// The copy saved on the device, shown when the server can't be reached.
    @ObservationIgnored private let offlineCopy: @MainActor () -> Book?
    /// Whether what's shown is that saved copy.
    public private(set) var isOffline = false

    public init(client: AudiobookshelfClient, itemID: String, offlineCopy: @escaping @MainActor () -> Book? = { nil }) {
        self.client = client
        self.itemID = itemID
        self.offlineCopy = offlineCopy
    }

    public var book: Book? {
        if case .loaded(let book) = state { book } else { nil }
    }

    public func load() async {
        if book == nil { state = .loading }
        do {
            state = .loaded(try await client.book(itemID))
            isOffline = false
        } catch {
            if Task.isCancelled { return }
            // A failed refresh keeps the book shown.
            if book == nil {
                if let saved = offlineCopy() {
                    state = .loaded(saved)
                    isOffline = true
                } else {
                    state = .failed(error.localizedDescription)
                }
            }
        }
    }
}
