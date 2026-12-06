import Foundation
import Observation

/// One book's bookmarks, kept on the Audiobookshelf server (so the web player
/// and other apps see them). A change shows at once and is undone, with a
/// message, if the server refuses it.
@MainActor
@Observable
public final class AudiobookBookmarksModel {
    public private(set) var bookmarks: [Bookmark] = []
    public private(set) var errorMessage: String?

    @ObservationIgnored private let client: AudiobookshelfClient
    @ObservationIgnored private let itemID: String

    public init(client: AudiobookshelfClient, itemID: String) {
        self.client = client
        self.itemID = itemID
    }

    public func load() async {
        do {
            let mine = try await client.me().bookmarks.filter { $0.itemID == itemID }
            bookmarks = mine.sorted { $0.time < $1.time }
        } catch {
            if !Task.isCancelled, bookmarks.isEmpty { errorMessage = error.localizedDescription }
        }
    }

    /// Saves the place. The server keys bookmarks by whole seconds, so a second
    /// bookmark in the same second replaces the first (it's returned either way).
    @discardableResult
    public func add(at time: TimeInterval, title: String) async -> Bookmark {
        let whole = TimeInterval(Int(max(time, 0)))
        let bookmark = Bookmark(itemID: itemID, time: whole, title: title, createdAt: .now)
        let before = bookmarks
        bookmarks = (bookmarks.filter { $0.time != whole } + [bookmark]).sorted { $0.time < $1.time }
        errorMessage = nil
        do {
            try await client.addBookmark(itemID: itemID, time: whole, title: title)
        } catch {
            bookmarks = before
            errorMessage = "Couldn't save the bookmark: \(error.localizedDescription)"
        }
        return bookmark
    }

    public func rename(_ bookmark: Bookmark, to title: String) async {
        guard let index = bookmarks.firstIndex(where: { $0.time == bookmark.time }) else { return }
        let before = bookmarks
        bookmarks[index].title = title
        errorMessage = nil
        do {
            try await client.renameBookmark(itemID: itemID, time: bookmark.time, title: title)
        } catch {
            bookmarks = before
            errorMessage = "Couldn't rename the bookmark: \(error.localizedDescription)"
        }
    }

    public func delete(_ bookmark: Bookmark) async {
        let before = bookmarks
        bookmarks.removeAll { $0.time == bookmark.time }
        errorMessage = nil
        do {
            try await client.deleteBookmark(itemID: itemID, time: bookmark.time)
        } catch {
            bookmarks = before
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
