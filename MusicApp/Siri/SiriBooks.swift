import Foundation
import NavidromeCore

/// What Siri needs from the Audiobookshelf side, through the shared `AppModel`
/// as music's `SiriAccess` does: it runs in the app's process, and with no
/// server connected there is nothing to find or play.
enum SiriBooks {
    struct Access: Sendable {
        let client: AudiobookshelfClient
        let libraryID: String
    }

    @MainActor
    static func connected() -> Access? {
        let connection = AppModel.shared.audiobooks
        guard let client = connection.client, let libraryID = connection.credentials?.libraryID else { return nil }
        return Access(client: client, libraryID: libraryID)
    }

    nonisolated static func access() async throws -> Access {
        guard let access = await MainActor.run(body: { connected() }) else { throw SiriError.booksNotConnected }
        return access
    }

    nonisolated static func summary(of book: Book) -> BookSummary {
        BookSummary(
            id: book.id, title: book.title, subtitle: book.subtitle, author: book.authors.isEmpty ? nil : book.authors.joined(separator: ", "),
            duration: book.duration, hasCover: book.hasCover
        )
    }

    /// The book being listened to, else the first of Continue Listening.
    @MainActor
    static func finder() -> BookRequestFinder? {
        guard let access = connected() else { return nil }
        return BookRequestFinder(sources: .init(
            search: { try await access.client.search($0, in: access.libraryID) },
            current: {
                if let book = await MainActor.run(body: { AppModel.shared.books.book }) { return summary(of: book) }
                let shelves = try? await access.client.shelves(in: access.libraryID, limit: 5)
                return shelves?.first { $0.id == "continue-listening" }?.books.first
            }
        ))
    }

    /// Opens the book (from the downloaded copy when the server can't be
    /// reached) and plays it from where it was; a book already open just plays.
    @MainActor
    static func play(id: String) async throws {
        let model = AppModel.shared
        guard let client = model.audiobooks.client else { throw SiriError.booksNotConnected }
        // The book services (and so the hand-over between music and books) exist.
        model.prepareBookServices()
        if model.books.book?.id == id {
            model.books.play()
            return
        }
        let downloads = model.bookDownloads
        let detail = AudiobookDetailModel(client: client, itemID: id, offlineCopy: { downloads.downloadedBook(id) })
        await detail.load()
        guard let book = detail.book else {
            if case .failed(let message) = detail.state { throw SiriError.server(message) }
            throw SiriError.notFound
        }
        model.books.play(book)
    }

    /// "Continue my audiobook in Bzide".
    @MainActor
    static func continueListening() async throws {
        guard connected() != nil, let finder = finder() else { throw SiriError.booksNotConnected }
        guard let book = await finder.resume() else { throw SiriError.nothingToContinue }
        try await play(id: book.id)
    }
}
