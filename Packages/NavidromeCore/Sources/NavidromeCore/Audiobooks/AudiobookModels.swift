import Foundation

// What Audiobookshelf (ABS) sends about books, read defensively like the
// Subsonic models: a missing or oddly typed field is absent, never a failure,
// and a broken element is dropped from a list instead of failing the list.

private enum ServerKeys: String, CodingKey {
    case id, name, title, subtitle, media, metadata, duration, numTracks, numChapters, coverPath, addedAt
    case authorName, narratorName, seriesName, authors, narrators, series, description, descriptionPlain
    case chapters, tracks, start, end, index, startOffset, contentUrl, mimeType
    case libraryId, libraryItemId, libraryItem, mediaType, userMediaProgress
    case currentTime, progress, isFinished, lastUpdate, time, createdAt
    case displayTitle, displayAuthor, audioTracks, mediaMetadata
    case label, type, entities, numBooks, books
}

extension KeyedDecodingContainer {
    /// A number, or a string holding one.
    fileprivate func lenientDouble(_ key: Key) -> Double? {
        if let value = try? decodeIfPresent(Double.self, forKey: key) { return value }
        if let value = try? decodeIfPresent(String.self, forKey: key) { return Double(value) }
        return nil
    }

    /// ABS dates are milliseconds since 1970.
    fileprivate func lenientMilliseconds(_ key: Key) -> Date? {
        lenientDouble(key).map { Date(timeIntervalSince1970: $0 / 1000) }
    }
}

/// A book library on the server (podcast libraries aren't supported).
public struct AudiobookLibrary: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct BookChapter: Sendable, Equatable, Identifiable {
    public var id: Int
    /// Seconds from the start of the book.
    public var start: TimeInterval
    public var end: TimeInterval
    public var title: String

    public init(id: Int, start: TimeInterval, end: TimeInterval, title: String) {
        self.id = id
        self.start = start
        self.end = end
        self.title = title
    }
}

/// One audio file of a book. A book is one track (an m4b with chapter marks)
/// or many (a file per part); `startOffset` is where the file begins in the book.
public struct AudioTrack: Sendable, Equatable {
    /// From 1.
    public var index: Int
    public var startOffset: TimeInterval
    public var duration: TimeInterval
    /// The path on the server, such as `/api/items/<id>/file/<ino>`. It carries
    /// no credentials: the client adds them (see `AudiobookshelfClient.streamURL`).
    public var contentPath: String
    public var mimeType: String?

    public init(index: Int, startOffset: TimeInterval, duration: TimeInterval, contentPath: String, mimeType: String? = nil) {
        self.index = index
        self.startOffset = startOffset
        self.duration = duration
        self.contentPath = contentPath
        self.mimeType = mimeType
    }
}

/// A book in a list: enough to draw a row or a cover.
public struct BookSummary: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var subtitle: String?
    public var author: String?
    public var narrator: String?
    public var series: String?
    public var duration: TimeInterval
    public var addedAt: Date?
    /// Whether the server has a cover for it.
    public var hasCover: Bool

    public init(
        id: String, title: String, subtitle: String? = nil, author: String? = nil, narrator: String? = nil,
        series: String? = nil, duration: TimeInterval = 0, addedAt: Date? = nil, hasCover: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.author = author
        self.narrator = narrator
        self.series = series
        self.duration = duration
        self.addedAt = addedAt
        self.hasCover = hasCover
    }
}

extension BookSummary: Decodable {
    /// From a library item (`/items`, a shelf or a search hit).
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: ServerKeys.self)
        let media = try? c.nestedContainer(keyedBy: ServerKeys.self, forKey: .media)
        let metadata = try? media?.nestedContainer(keyedBy: ServerKeys.self, forKey: .metadata)
        func text(_ key: ServerKeys) -> String? {
            metadata?.lenientString(key).flatMap { $0.isEmpty ? nil : $0 }
        }
        self.init(
            id: try c.requiredID(.id),
            title: text(.title) ?? "Untitled",
            subtitle: text(.subtitle),
            author: text(.authorName),
            narrator: text(.narratorName),
            series: text(.seriesName),
            duration: media?.lenientDouble(.duration) ?? 0,
            addedAt: c.lenientMilliseconds(.addedAt),
            hasCover: (try? media?.decodeIfPresent(String.self, forKey: .coverPath)).flatMap { $0 }?.isEmpty == false
        )
    }
}

/// How far a user has listened to a book.
public struct BookProgress: Sendable, Equatable {
    public var itemID: String
    public var currentTime: TimeInterval
    public var duration: TimeInterval
    /// 0...1. The server doesn't always recompute it when only the position is
    /// set, so `fraction` is worked out from the times instead.
    public var progress: Double
    public var isFinished: Bool
    public var lastUpdate: Date?

    public init(itemID: String, currentTime: TimeInterval, duration: TimeInterval, progress: Double = 0, isFinished: Bool = false, lastUpdate: Date? = nil) {
        self.itemID = itemID
        self.currentTime = currentTime
        self.duration = duration
        self.progress = progress
        self.isFinished = isFinished
        self.lastUpdate = lastUpdate
    }

    /// 0...1 from the position and length.
    public var fraction: Double {
        guard duration > 0 else { return 0 }
        return min(max(currentTime / duration, 0), 1)
    }
}

extension BookProgress: Decodable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: ServerKeys.self)
        self.init(
            itemID: try c.requiredID(.libraryItemId),
            currentTime: c.lenientDouble(.currentTime) ?? 0,
            duration: c.lenientDouble(.duration) ?? 0,
            progress: c.lenientDouble(.progress) ?? 0,
            isFinished: c.lenientBool(.isFinished) ?? false,
            lastUpdate: c.lenientMilliseconds(.lastUpdate)
        )
    }
}

/// A saved place in a book. The server keys bookmarks by item and time.
public struct Bookmark: Sendable, Equatable, Identifiable {
    public var itemID: String
    public var time: TimeInterval
    public var title: String
    public var createdAt: Date?
    public var id: String { "\(itemID)#\(time)" }

    public init(itemID: String, time: TimeInterval, title: String, createdAt: Date? = nil) {
        self.itemID = itemID
        self.time = time
        self.title = title
        self.createdAt = createdAt
    }
}

extension Bookmark: Decodable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: ServerKeys.self)
        self.init(
            itemID: try c.requiredID(.libraryItemId),
            time: c.lenientDouble(.time) ?? 0,
            title: c.lenientString(.title) ?? "",
            createdAt: c.lenientMilliseconds(.createdAt)
        )
    }
}

/// A book with everything needed to show and play it.
public struct Book: Sendable, Equatable, Identifiable {
    public var id: String
    public var libraryID: String?
    public var title: String
    public var subtitle: String?
    public var authors: [String]
    public var narrators: [String]
    public var series: [String]
    public var description: String?
    public var duration: TimeInterval
    public var chapters: [BookChapter]
    public var tracks: [AudioTrack]
    public var hasCover: Bool
    public var progress: BookProgress?

    public init(
        id: String, libraryID: String? = nil, title: String, subtitle: String? = nil, authors: [String] = [], narrators: [String] = [],
        series: [String] = [], description: String? = nil, duration: TimeInterval = 0, chapters: [BookChapter] = [],
        tracks: [AudioTrack] = [], hasCover: Bool = false, progress: BookProgress? = nil
    ) {
        self.id = id
        self.libraryID = libraryID
        self.title = title
        self.subtitle = subtitle
        self.authors = authors
        self.narrators = narrators
        self.series = series
        self.description = description
        self.duration = duration
        self.chapters = chapters
        self.tracks = tracks
        self.hasCover = hasCover
        self.progress = progress
    }
}

private struct NamedEntry: Decodable {
    let name: String?

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: ServerKeys.self)
        name = c.lenientString(.name)
    }
}

extension BookChapter: Decodable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: ServerKeys.self)
        guard let start = c.lenientDouble(.start), let end = c.lenientDouble(.end) else {
            throw DecodingError.keyNotFound(ServerKeys.start, .init(codingPath: c.codingPath, debugDescription: "Chapter without times"))
        }
        self.init(id: c.lenientInt(.id) ?? 0, start: start, end: max(end, start), title: c.lenientString(.title) ?? "")
    }
}

extension AudioTrack: Decodable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: ServerKeys.self)
        guard let path = c.lenientString(.contentUrl), !path.isEmpty else {
            throw DecodingError.keyNotFound(ServerKeys.contentUrl, .init(codingPath: c.codingPath, debugDescription: "Track without a file"))
        }
        self.init(
            index: c.lenientInt(.index) ?? 1,
            startOffset: c.lenientDouble(.startOffset) ?? 0,
            duration: c.lenientDouble(.duration) ?? 0,
            contentPath: path,
            mimeType: c.lenientString(.mimeType)
        )
    }
}

extension Book: Decodable {
    /// From `GET /api/items/{id}?expanded=1&include=progress`.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: ServerKeys.self)
        let media = try c.nestedContainer(keyedBy: ServerKeys.self, forKey: .media)
        let metadata = try? media.nestedContainer(keyedBy: ServerKeys.self, forKey: .metadata)
        func text(_ key: ServerKeys) -> String? {
            metadata?.lenientString(key).flatMap { $0.isEmpty ? nil : $0 }
        }
        func names(_ key: ServerKeys) -> [String] {
            (metadata?.lossyArray(NamedEntry.self, forKey: key) ?? []).compactMap(\.name).filter { !$0.isEmpty }
        }
        let tracks = media.lossyArray(AudioTrack.self, forKey: .tracks).sorted { $0.index < $1.index }
        self.init(
            id: try c.requiredID(.id),
            libraryID: c.lenientString(.libraryId),
            title: text(.title) ?? "Untitled",
            subtitle: text(.subtitle),
            authors: names(.authors),
            narrators: names(.narrators),
            series: names(.series),
            description: text(.descriptionPlain) ?? text(.description),
            duration: media.lenientDouble(.duration) ?? tracks.reduce(0) { $0 + $1.duration },
            chapters: media.lossyArray(BookChapter.self, forKey: .chapters).sorted { $0.start < $1.start },
            tracks: tracks,
            hasCover: (try? media.decodeIfPresent(String.self, forKey: .coverPath)).flatMap { $0 }?.isEmpty == false,
            progress: try? c.decodeIfPresent(BookProgress.self, forKey: .userMediaProgress)
        )
    }
}

/// A row of books on the home screen (Continue Listening, Recently Added).
public struct BookShelf: Sendable, Equatable, Identifiable {
    public var id: String
    public var label: String
    public var books: [BookSummary]

    public init(id: String, label: String, books: [BookSummary]) {
        self.id = id
        self.label = label
        self.books = books
    }
}

/// A page of a library's books.
public struct BookPage: Sendable, Equatable {
    public var books: [BookSummary]
    public var total: Int
    /// From 0.
    public var page: Int
}

public struct AudiobookAuthor: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var bookCount: Int
}

extension AudiobookAuthor: Decodable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: ServerKeys.self)
        self.init(id: try c.requiredID(.id), name: c.lenientString(.name) ?? "", bookCount: c.lenientInt(.numBooks) ?? 0)
    }
}

/// Listening to one book, as the server tracks it (progress syncs against `id`).
public struct PlaySession: Sendable, Equatable {
    public var id: String
    public var itemID: String
    public var title: String
    public var author: String?
    public var tracks: [AudioTrack]
    public var chapters: [BookChapter]
    /// Where the server says to start, in seconds from the start of the book.
    public var currentTime: TimeInterval
    public var duration: TimeInterval
}

extension PlaySession: Decodable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: ServerKeys.self)
        self.init(
            id: try c.requiredID(.id),
            itemID: try c.requiredID(.libraryItemId),
            title: c.lenientString(.displayTitle) ?? "Untitled",
            author: c.lenientString(.displayAuthor).flatMap { $0.isEmpty ? nil : $0 },
            tracks: c.lossyArray(AudioTrack.self, forKey: .audioTracks).sorted { $0.index < $1.index },
            chapters: c.lossyArray(BookChapter.self, forKey: .chapters).sorted { $0.start < $1.start },
            currentTime: c.lenientDouble(.currentTime) ?? 0,
            duration: c.lenientDouble(.duration) ?? 0
        )
    }
}

/// What a search found.
public struct BookSearchResults: Sendable, Equatable {
    public var books: [BookSummary]
    public var authors: [AudiobookAuthor]
}

/// A series of books, with the books the server lists for it.
public struct BookSeries: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var books: [BookSummary]
}

extension BookSeries: Decodable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: ServerKeys.self)
        self.init(id: try c.requiredID(.id), name: c.lenientString(.name) ?? "", books: c.lossyArray(BookSummary.self, forKey: .books))
    }
}

public struct BookSeriesPage: Sendable, Equatable {
    public var series: [BookSeries]
    public var total: Int
}
