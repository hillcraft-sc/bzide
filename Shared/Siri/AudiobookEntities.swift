import AppIntents
import NavidromeCore

// An audiobook as Siri sees it, with the system's audio schema (`.audio.audiobook`,
// which replaces the deprecated books play-audiobook intent) so "play Dune in
// Bzide" can name one. The id is the Audiobookshelf item's id.

@AppEntity(schema: .audio.audiobook)
struct AudiobookEntity {
    static let defaultQuery = AudiobookEntityQuery()

    var title: String?
    var author: String?
    var narrator: String?
    var genre: String?
    var publisher: String?
    var seriesTitle: String?
    var releaseDate: Date?
    var purchaseDate: Date?
    var duration: TimeInterval

    let id: String

    var displayRepresentation: DisplayRepresentation {
        let name = title ?? ""
        return DisplayRepresentation(
            title: "\(name)",
            subtitle: author.map { "\($0)" },
            image: .init(systemName: "book.closed"),
            synonyms: author.map { ["\(name) by \($0)"] } ?? []
        )
    }

    init(_ book: BookSummary) {
        // Same order as SongEntity: the macro wraps most schema properties.
        id = book.id
        duration = book.duration
        title = book.title
        author = book.author
        narrator = nil
        genre = nil
        publisher = nil
        seriesTitle = nil
        releaseDate = nil
        purchaseDate = nil
    }
}

struct AudiobookEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [AudiobookEntity] {
        let access = try await SiriBooks.access()
        var books: [AudiobookEntity] = []
        for id in identifiers {
            if let book = try? await access.client.book(id) { books.append(AudiobookEntity(SiriBooks.summary(of: book))) }
        }
        return books
    }

    func entities(matching string: String) async throws -> [AudiobookEntity] {
        let access = try await SiriBooks.access()
        return try await access.client.search(string, in: access.libraryID).books.map(AudiobookEntity.init)
    }
}
