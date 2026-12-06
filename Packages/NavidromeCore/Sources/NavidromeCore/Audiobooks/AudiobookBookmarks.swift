import Foundation
import Observation
import os

/// A bookmark made without a connection, kept until the server can be told.
public struct PendingBookmark: Sendable, Equatable, Codable, Identifiable {
    public var itemID: String
    public var time: TimeInterval
    public var title: String
    public var createdAt: Date
    public var id: String { "\(itemID)#\(time)" }

    public init(itemID: String, time: TimeInterval, title: String, createdAt: Date = .now) {
        self.itemID = itemID
        self.time = time
        self.title = title
        self.createdAt = createdAt
    }
}

private struct StoredBookmarks: Sendable, Codable {
    var items: [PendingBookmark] = []
}

/// Bookmarks waiting to reach the server, saved on this device so they survive
/// the app closing. A bookmark goes in here first and comes out once the
/// server has it.
@MainActor
@Observable
public final class BookmarkOutbox {
    public private(set) var items: [PendingBookmark] = []

    @ObservationIgnored private let writer: BackgroundFileWriter<StoredBookmarks>?
    @ObservationIgnored private var isFlushing = false
    private static let logger = Logger(subsystem: "MusicApp", category: "BookmarkOutbox")

    /// With no file, nothing is saved (tests, and a fallback if there's nowhere to keep it).
    public init(fileURL: URL? = nil) {
        writer = fileURL.map { BackgroundFileWriter(fileURL: $0) }
        if let fileURL, let data = try? Data(contentsOf: fileURL) {
            do {
                items = try JSONDecoder().decode(StoredBookmarks.self, from: data).items
            } catch {
                Self.logger.error("Waiting bookmarks unreadable, starting empty: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// `Application Support/BookmarkOutbox.json`.
    public static func applicationSupportFile() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "BookmarkOutbox.json")
    }

    public func pending(for itemID: String) -> [PendingBookmark] {
        items.filter { $0.itemID == itemID }
    }

    public func contains(itemID: String, time: TimeInterval) -> Bool {
        items.contains { $0.itemID == itemID && $0.time == time }
    }

    /// One per book and second, like the server.
    func add(_ bookmark: PendingBookmark) {
        items.removeAll { $0.id == bookmark.id }
        items.append(bookmark)
        persist()
    }

    func rename(itemID: String, time: TimeInterval, to title: String) {
        guard let index = items.firstIndex(where: { $0.itemID == itemID && $0.time == time }) else { return }
        items[index].title = title
        persist()
    }

    func remove(itemID: String, time: TimeInterval) {
        items.removeAll { $0.itemID == itemID && $0.time == time }
        persist()
    }

    /// Forgets everything waiting (the login they belonged to is gone).
    public func removeAll() {
        items = []
        persist()
    }

    /// Sends what's waiting, oldest first. A connection problem stops it (the
    /// rest keep waiting); a bookmark the server refuses is dropped, so one bad
    /// one can't block the others. Returns how many reached the server.
    @discardableResult
    public func flush(using client: AudiobookshelfClient) async -> Int {
        guard !isFlushing else { return 0 }
        isFlushing = true
        defer { isFlushing = false }
        var sent = 0
        for bookmark in items.sorted(by: { $0.createdAt < $1.createdAt }) {
            // Changed or removed while an earlier one was being sent.
            guard let current = items.first(where: { $0.id == bookmark.id }) else { continue }
            do {
                try await client.addBookmark(itemID: current.itemID, time: current.time, title: current.title)
                remove(itemID: current.itemID, time: current.time)
                sent += 1
            } catch AudiobookshelfError.network {
                break
            } catch {
                Self.logger.error("Dropped a bookmark the server refused: \(String(describing: error), privacy: .public)")
                remove(itemID: current.itemID, time: current.time)
            }
        }
        return sent
    }

    private func persist() {
        writer?.save(StoredBookmarks(items: items))
    }
}

/// One book's bookmarks, kept on the Audiobookshelf server (so the web player
/// and other apps see them). Made without a connection, a bookmark waits in the
/// outbox and shows as waiting; the server refusing one undoes it, with a message.
@MainActor
@Observable
public final class AudiobookBookmarksModel {
    /// What the server has, as last read, plus what it has just accepted.
    private var confirmed: [Bookmark] = []
    public private(set) var errorMessage: String?

    @ObservationIgnored private let client: AudiobookshelfClient
    @ObservationIgnored private let itemID: String
    @ObservationIgnored private let outbox: BookmarkOutbox

    public init(client: AudiobookshelfClient, itemID: String, outbox: BookmarkOutbox = BookmarkOutbox()) {
        self.client = client
        self.itemID = itemID
        self.outbox = outbox
    }

    /// The server's bookmarks and those still waiting to be sent, by time.
    public var bookmarks: [Bookmark] {
        let waiting = outbox.pending(for: itemID).map {
            Bookmark(itemID: $0.itemID, time: $0.time, title: $0.title, createdAt: $0.createdAt)
        }
        let waitingTimes = Set(waiting.map(\.time))
        return (confirmed.filter { !waitingTimes.contains($0.time) } + waiting).sorted { $0.time < $1.time }
    }

    /// Whether the server hasn't been told about it yet.
    public func isWaiting(_ bookmark: Bookmark) -> Bool {
        outbox.contains(itemID: itemID, time: bookmark.time)
    }

    public func load() async {
        // What was made offline goes first, so it's in what the server answers.
        await outbox.flush(using: client)
        do {
            confirmed = try await client.me().bookmarks.filter { $0.itemID == itemID }
        } catch {
            if !Task.isCancelled, bookmarks.isEmpty { errorMessage = error.localizedDescription }
        }
    }

    /// Saves the place. The server keys bookmarks by whole seconds, so a second
    /// bookmark in the same second replaces the first (it's returned either way).
    @discardableResult
    public func add(at time: TimeInterval, title: String) async -> Bookmark {
        let whole = TimeInterval(Int(max(time, 0)))
        let pending = PendingBookmark(itemID: itemID, time: whole, title: title)
        let bookmark = Bookmark(itemID: itemID, time: whole, title: title, createdAt: pending.createdAt)
        errorMessage = nil
        // Kept first, so it isn't lost if the app closes before the server answers.
        outbox.add(pending)
        do {
            try await client.addBookmark(itemID: itemID, time: whole, title: title)
            confirmed = confirmed.filter { $0.time != whole } + [bookmark]
            outbox.remove(itemID: itemID, time: whole)
        } catch AudiobookshelfError.network {
            // No connection: it stays, marked as waiting, and is sent when the network is back.
        } catch {
            outbox.remove(itemID: itemID, time: whole)
            errorMessage = "Couldn't save the bookmark: \(error.localizedDescription)"
        }
        return bookmark
    }

    public func rename(_ bookmark: Bookmark, to title: String) async {
        errorMessage = nil
        if isWaiting(bookmark) {
            outbox.rename(itemID: itemID, time: bookmark.time, to: title)
            return
        }
        guard let index = confirmed.firstIndex(where: { $0.time == bookmark.time }) else { return }
        let before = confirmed
        confirmed[index].title = title
        do {
            try await client.renameBookmark(itemID: itemID, time: bookmark.time, title: title)
        } catch {
            confirmed = before
            errorMessage = "Couldn't rename the bookmark: \(error.localizedDescription)"
        }
    }

    public func delete(_ bookmark: Bookmark) async {
        errorMessage = nil
        if isWaiting(bookmark) {
            outbox.remove(itemID: itemID, time: bookmark.time)
            return
        }
        let before = confirmed
        confirmed.removeAll { $0.time == bookmark.time }
        do {
            try await client.deleteBookmark(itemID: itemID, time: bookmark.time)
        } catch {
            confirmed = before
            errorMessage = "Couldn't delete the bookmark: \(error.localizedDescription)"
        }
    }

    public func dismissError() { errorMessage = nil }
}

/// Lets the sleep timer treat a chapter of a book as the "song" it can stop
/// at the end of. Without chapters, the whole book is the one chapter.
@MainActor
public final class BookSleepTarget: SleepTimerTarget {
    private let engine: AudiobookEngine
    /// A stable id per chapter: the timer tells chapters apart by id.
    private var ids: [String: UUID] = [:]

    public init(engine: AudiobookEngine) {
        self.engine = engine
    }

    public var isPlaying: Bool { engine.isPlaying }
    public var isLive: Bool { false }

    public var currentEntryID: QueueEntry.ID? {
        guard let book = engine.book else { return nil }
        let key = "\(book.id)#\(engine.currentChapter?.id ?? -1)"
        if let id = ids[key] { return id }
        let id = UUID()
        ids[key] = id
        return id
    }

    public var position: TimeInterval { engine.position - (engine.currentChapter?.start ?? 0) }

    public var duration: TimeInterval? {
        if let chapter = engine.currentChapter { return chapter.end - chapter.start }
        return engine.book?.duration
    }

    public var outputVolume: Float {
        get { engine.outputVolume }
        set { engine.outputVolume = newValue }
    }

    public func pause() { engine.pause() }
}
