import Foundation

/// Answers Siri's audio search for audiobooks (Gitea #69), next to music's
/// `AudioRequestFinder`: "play Dune in Bzide", "play the audiobook Dune",
/// "continue my audiobook in Bzide".
/// - A request that names nothing in particular ("my audiobook") carries on
///   with the book being listened to.
/// - A named one searches the server and stops waiting after `deadline` with
///   what it has (Siri falls back to Apple's apps when an answer is slow).
/// - Exact title matches come first, then the server's order.
public struct BookRequestFinder: Sendable {
    public struct Sources: Sendable {
        public var search: @Sendable (_ query: String) async throws -> BookSearchResults
        /// The book being listened to, or the first of Continue Listening.
        public var current: @Sendable () async -> BookSummary?

        public init(
            search: @escaping @Sendable (_ query: String) async throws -> BookSearchResults,
            current: @escaping @Sendable () async -> BookSummary?
        ) {
            self.search = search
            self.current = current
        }
    }

    /// What Siri's words ask for.
    public struct Request: Sendable, Equatable {
        /// The title or author asked for; empty means "whatever I was listening to".
        public var text: String
        /// The word "audiobook" or "book" was said: books, not music.
        public var namesBooks: Bool
    }

    private let sources: Sources
    private let deadline: Duration

    public init(sources: Sources, deadline: Duration = .seconds(4)) {
        self.sources = sources
        self.deadline = deadline
    }

    /// The book to carry on with ("continue my audiobook").
    public func resume() async -> BookSummary? {
        await sources.current()
    }

    /// Books for "play `query`", best first. Nothing named gives the book to carry on with.
    public func find(_ query: String) async -> [BookSummary] {
        let request = Self.parse(query)
        guard !request.text.isEmpty else { return await resume().map { [$0] } ?? [] }
        let wanted = request.text
        let sources = sources
        let deadline = deadline
        let found: BookSearchResults? = await withTaskGroup(of: BookSearchResults?.self) { group in
            group.addTask { try? await sources.search(wanted) }
            group.addTask {
                try? await Task.sleep(for: deadline)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        let books = found?.books ?? []
        return books.filter { Self.same($0.title, wanted) } + books.filter { !Self.same($0.title, wanted) }
    }

    /// Whether `book` is what `query` names exactly (so it should beat music of a similar name).
    public static func isExactMatch(_ book: BookSummary, for query: String) -> Bool {
        let text = parse(query).text
        return !text.isEmpty && same(book.title, text)
    }

    // MARK: - Reading the words

    /// Words that say the request is about audiobooks. Only these are taken
    /// out of a title; plain "book" is left alone, as titles have it ("The Book Thief").
    private static let audiobookWords = ["audiobooks", "audiobook", "audio books", "audio book"]
    /// Nothing named in particular: carry on with the book being listened to.
    /// ("book" alone counts only as a whole phrase, for the same reason.)
    private static let genericRequests: Set<String> = [
        "", "my", "the", "a", "some", "my last", "my current", "last", "current", "where i left off",
        "book", "my book", "the book", "a book", "my current book", "my last book", "current book", "last book",
    ]
    private static let fillers = ["continue ", "resume ", "play ", "listen to ", "start ", "my ", "the ", "a "]

    /// What the words ask for: the app's name and the word "audiobook" taken
    /// out (so "the audiobook Dune in Bzide" is "Dune"), and generic requests
    /// ("my audiobook", "continue my book") reduced to nothing.
    public static func parse(_ query: String) -> Request {
        var text = AudioRequestFinder.whatToPlay(in: query)
        var namesBooks = false
        for word in audiobookWords {
            let lower = text.lowercased()
            if lower == word {
                text = ""
                namesBooks = true
            } else if lower.hasPrefix(word + " ") {
                text = String(text.dropFirst(word.count + 1))
                namesBooks = true
            } else if lower.hasSuffix(" " + word) {
                text = String(text.dropLast(word.count + 1))
                namesBooks = true
            } else if let range = lower.range(of: " " + word + " ") {
                // "play the audiobook Dune": what comes after is the title.
                text = String(text.dropFirst(lower.distance(from: lower.startIndex, to: range.upperBound)))
                namesBooks = true
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        }
        // Leading filler ("continue my audiobook") is only dropped when it
        // leaves nothing or the word "audiobook" was said: a title may begin
        // with "The", "A" or "Start".
        var stripped = text
        var changed = true
        while changed {
            changed = false
            for filler in fillers where stripped.lowercased().hasPrefix(filler) {
                stripped = String(stripped.dropFirst(filler.count))
                changed = true
            }
        }
        stripped = stripped.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if genericRequests.contains(stripped.lowercased()) {
            text = ""
            // "My book" with no other word still says it's a book.
            if query.lowercased().contains("book") { namesBooks = true }
        } else if namesBooks {
            text = stripped
        }
        return Request(text: text, namesBooks: namesBooks)
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespaces).compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}
