import Foundation
import Observation
import os

/// A book saved on the device, with everything needed to open and play it
/// without the server: its details, chapters and where its files are.
public struct DownloadedBook: Sendable, Equatable, Codable, Identifiable {
    public var book: Book
    public var addedAt: Date
    public var id: String { book.id }

    public init(book: Book, addedAt: Date = .now) {
        self.book = book
        self.addedAt = addedAt
    }

    private enum CodingKeys: String, CodingKey { case book, addedAt }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        book = try c.decode(StoredBook.self, forKey: .book).book
        addedAt = try c.decode(Date.self, forKey: .addedAt)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(StoredBook(book), forKey: .book)
        try c.encode(addedAt, forKey: .addedAt)
    }

    public var summary: BookSummary {
        BookSummary(
            id: book.id, title: book.title, subtitle: book.subtitle, author: book.authors.first, series: book.series.first,
            duration: book.duration, hasCover: book.hasCover
        )
    }
}

/// A book as saved on the device. (`Book` reads the server's JSON; this is
/// our own format, kept simple so it can be read back after app updates.)
private struct StoredBook: Codable {
    struct Chapter: Codable { var id: Int; var start: Double; var end: Double; var title: String }
    struct Track: Codable { var index: Int; var startOffset: Double; var duration: Double; var contentPath: String; var mimeType: String? }

    var id: String
    var libraryID: String?
    var title: String
    var subtitle: String?
    var authors: [String]
    var narrators: [String]
    var series: [String]
    var description: String?
    var duration: Double
    var hasCover: Bool
    var chapters: [Chapter]
    var tracks: [Track]

    init(_ book: Book) {
        id = book.id
        libraryID = book.libraryID
        title = book.title
        subtitle = book.subtitle
        authors = book.authors
        narrators = book.narrators
        series = book.series
        description = book.description
        duration = book.duration
        hasCover = book.hasCover
        chapters = book.chapters.map { Chapter(id: $0.id, start: $0.start, end: $0.end, title: $0.title) }
        tracks = book.tracks.map {
            Track(index: $0.index, startOffset: $0.startOffset, duration: $0.duration, contentPath: $0.contentPath, mimeType: $0.mimeType)
        }
    }

    var book: Book {
        Book(
            id: id, libraryID: libraryID, title: title, subtitle: subtitle, authors: authors, narrators: narrators, series: series,
            description: description, duration: duration,
            chapters: chapters.map { BookChapter(id: $0.id, start: $0.start, end: $0.end, title: $0.title) },
            tracks: tracks.map {
                AudioTrack(index: $0.index, startOffset: $0.startOffset, duration: $0.duration, contentPath: $0.contentPath, mimeType: $0.mimeType)
            },
            hasCover: hasCover
        )
    }
}

/// Where one book's download stands.
public enum BookDownloadState: Sendable, Equatable {
    case notDownloaded
    case waiting
    /// 0...1 across all its files.
    case downloading(progress: Double)
    case done
    case failed(String)
}

struct BookDownloadIndex: Sendable, Equatable, Codable {
    var books: [DownloadedBook] = []
    /// Keyed by `BookDownloadManager.key(_:_:)`.
    var files: [String: StoredFile] = [:]
}

/// Downloads books for listening without a connection, and keeps track of them.
/// A book is its audio files, fetched a couple at a time; it plays from the
/// device once every file is there. Modeled on `DownloadManager`, with a
/// folder and a background session of its own.
@MainActor
@Observable
public final class BookDownloadManager {
    public private(set) var books: [DownloadedBook] = []
    /// Changes when a cover is saved, so a screen showing the placeholder can look again.
    public private(set) var coverRevision = 0

    private var files: [String: StoredFile] = [:]
    private var active: [String: Double?] = [:]
    /// Files whose last attempt failed; tried again after a relaunch or Retry.
    private var failures: [String: String] = [:]

    @ObservationIgnored private let transport: any HeaderDownloadTransport
    @ObservationIgnored private let directory: URL
    /// The address of a track's file on the server.
    @ObservationIgnored private let downloadURL: (String, AudioTrack) -> URL?
    /// The login header, asked for as each file starts.
    @ObservationIgnored private let authorization: () async -> String
    @ObservationIgnored private let allowsCellular: () -> Bool
    /// Fetches a book's cover (the original size), to keep with the download.
    @ObservationIgnored private let fetchCover: (@MainActor (String) async -> Data?)?
    @ObservationIgnored private var fetchingCovers = Set<String>()
    /// Files handed to the transport, as opposed to waiting for their login header.
    @ObservationIgnored private var handedOver = Set<String>()

    static let maxConcurrent = 2
    nonisolated static let directoryName = "BookDownloads"
    private static let logger = Logger(subsystem: "MusicApp", category: "BookDownloads")

    public init(
        directory: URL, transport: any HeaderDownloadTransport,
        downloadURL: @escaping (String, AudioTrack) -> URL?, authorization: @escaping () async -> String,
        allowsCellular: @escaping () -> Bool,
        fetchCover: (@MainActor (String) async -> Data?)? = nil
    ) {
        self.fetchCover = fetchCover
        self.directory = directory
        self.transport = transport
        self.downloadURL = downloadURL
        self.authorization = authorization
        self.allowsCellular = allowsCellular
        let index = Self.loadIndex(from: directory)
        books = index.books
        files = index.files
        transport.onEvent = { [weak self] event in self?.handle(event) }
    }

    // MARK: - Queries

    static func key(_ itemID: String, _ track: AudioTrack) -> String { "\(itemID)|\(track.index)" }

    /// The book as saved, for opening without the server.
    public func downloadedBook(_ itemID: String) -> Book? {
        books.first { $0.id == itemID }?.book
    }

    /// A track's file on the device, if it's there.
    public func localFile(itemID: String, track: AudioTrack) -> URL? {
        guard let stored = files[Self.key(itemID, track)] else { return nil }
        let url = filesDirectory.appending(path: stored.fileName)
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    /// A downloaded book's cover, if it was saved.
    public func localCover(itemID: String) -> URL? {
        let url = coverURL(itemID)
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    private func coverURL(_ itemID: String) -> URL {
        // The id is the server's; keep it from naming anything but a file here.
        let safe = itemID.replacingOccurrences(of: "/", with: "_")
        return directory.appending(path: "Covers").appending(path: "\(safe).jpg")
    }

    public func state(ofBook itemID: String) -> BookDownloadState {
        guard let book = books.first(where: { $0.id == itemID })?.book else { return .notDownloaded }
        guard !book.tracks.isEmpty else { return .done }
        var done = 0
        var progress = 0.0
        var failure: String?
        var anyActive = false
        for track in book.tracks {
            let key = Self.key(itemID, track)
            if files[key] != nil {
                done += 1
                progress += 1
            } else if let fraction = active[key] {
                anyActive = true
                progress += fraction ?? 0
            } else if let message = failures[key] {
                failure = message
            }
        }
        if done == book.tracks.count { return .done }
        if let failure, !anyActive { return .failed(failure) }
        if anyActive || done > 0 { return .downloading(progress: progress / Double(book.tracks.count)) }
        return .waiting
    }

    /// Newest first.
    public var newestFirst: [DownloadedBook] { books.sorted { $0.addedAt > $1.addedAt } }

    public var totalBytes: Int64 { files.values.reduce(0) { $0 + $1.bytes } }

    // MARK: - Commands

    /// Downloads a book. One already downloaded gets its details refreshed and
    /// any missing file fetched.
    public func download(_ book: Book) {
        if let index = books.firstIndex(where: { $0.id == book.id }) {
            books[index].book = book
        } else {
            books.append(DownloadedBook(book: book))
        }
        for track in book.tracks { failures[Self.key(book.id, track)] = nil }
        saveIndex()
        startWaitingDownloads()
        fetchMissingCovers()
    }

    /// Keeps each downloaded book's cover on the device, so it shows offline.
    /// A cover that can't be fetched now is tried again at the next launch or download.
    private func fetchMissingCovers() {
        guard let fetchCover else { return }
        for downloaded in books where downloaded.book.hasCover {
            let id = downloaded.id
            guard localCover(itemID: id) == nil, fetchingCovers.insert(id).inserted else { continue }
            Task { [weak self] in
                let data = await fetchCover(id)
                guard let self else { return }
                fetchingCovers.remove(id)
                // Removed while it was being fetched: nothing wants it now.
                guard let data, !data.isEmpty, books.contains(where: { $0.id == id }) else { return }
                let url = coverURL(id)
                do {
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: url, options: .atomic)
                    coverRevision += 1
                } catch {
                    Self.logger.error("Couldn't save a cover: \(String(describing: error), privacy: .public)")
                }
            }
        }
    }

    public func remove(_ itemID: String) {
        guard let removed = books.first(where: { $0.id == itemID }) else { return }
        books.removeAll { $0.id == itemID }
        try? FileManager.default.removeItem(at: coverURL(itemID))
        for track in removed.book.tracks {
            let key = Self.key(itemID, track)
            if let stored = files.removeValue(forKey: key) {
                try? FileManager.default.removeItem(at: filesDirectory.appending(path: stored.fileName))
            }
            handedOver.remove(key)
            if active.removeValue(forKey: key) != nil { transport.cancel(songID: key) }
            failures[key] = nil
        }
        saveIndex()
        startWaitingDownloads()
    }

    public func removeAll() {
        for book in books { remove(book.id) }
    }

    public func retryFailed(_ itemID: String) {
        for track in downloadedBook(itemID)?.tracks ?? [] { failures[Self.key(itemID, track)] = nil }
        startWaitingDownloads()
    }

    /// The network is back (or switched): files that failed are tried again,
    /// and any the system no longer has running (it can drop one while the
    /// connection is down) are started over.
    public func networkBecameAvailable() async {
        let running = await transport.activeSongIDs()
        for key in active.keys where handedOver.contains(key) && !running.contains(key) {
            active[key] = nil
            handedOver.remove(key)
        }
        for key in failures.keys { failures[key] = nil }
        startWaitingDownloads()
    }

    /// Reconnects with downloads the system kept running while the app was gone.
    public func resume() async {
        for key in await transport.activeSongIDs() where active[key] == nil {
            if isWanted(key), files[key] == nil {
                active[key] = .some(nil)
            } else {
                transport.cancel(songID: key)
            }
        }
        startWaitingDownloads()
        fetchMissingCovers()
    }

    // MARK: - Downloading

    private func startWaitingDownloads() {
        for (itemID, track) in waitingTracks() {
            guard active.count < Self.maxConcurrent else { return }
            let key = Self.key(itemID, track)
            guard let url = downloadURL(itemID, track) else {
                failures[key] = "The server has no address for this file."
                continue
            }
            active[key] = .some(nil)
            let cellular = allowsCellular()
            Task { [weak self] in
                guard let self else { return }
                let header = await authorization()
                // Removed while the login was being fetched.
                guard active[key] != nil else { return }
                handedOver.insert(key)
                transport.start(songID: key, from: url, headers: ["Authorization": header], allowsCellular: cellular)
            }
        }
    }

    private func waitingTracks() -> [(String, AudioTrack)] {
        var waiting: [(String, AudioTrack)] = []
        for downloaded in books.sorted(by: { $0.addedAt < $1.addedAt }) {
            for track in downloaded.book.tracks {
                let key = Self.key(downloaded.id, track)
                if files[key] == nil, active[key] == nil, failures[key] == nil { waiting.append((downloaded.id, track)) }
            }
        }
        return waiting
    }

    private func handle(_ event: DownloadEvent) {
        switch event {
        case .progress(let key, let fraction):
            guard let current = active[key] else { return }
            if let current, let fraction, abs(fraction - current) < 0.01 { return }
            active[key] = .some(fraction)
        case .finished(let key, let file, let fileExtension):
            active[key] = nil
            handedOver.remove(key)
            store(file, for: key, fileExtension: fileExtension)
            startWaitingDownloads()
        case .failed(let key, let message):
            handedOver.remove(key)
            guard active.removeValue(forKey: key) != nil else { return }
            Self.logger.error("Book download failed: \(message, privacy: .public)")
            failures[key] = message
            startWaitingDownloads()
        }
    }

    private func isWanted(_ key: String) -> Bool {
        books.contains { downloaded in downloaded.book.tracks.contains { Self.key(downloaded.id, $0) == key } }
    }

    private func store(_ file: URL, for key: String, fileExtension: String?) {
        let fileManager = FileManager.default
        guard isWanted(key) else {
            try? fileManager.removeItem(at: file)
            return
        }
        // The player decides how to read a file by its name.
        let suffix = fileExtension ?? "m4b"
        let fileName = "\(key.replacingOccurrences(of: "|", with: "-")).\(suffix)"
        let destination = filesDirectory.appending(path: fileName)
        do {
            try fileManager.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: destination.path(percentEncoded: false)) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.moveItem(at: file, to: destination)
            let size = try fileManager.attributesOfItem(atPath: destination.path(percentEncoded: false))[.size] as? Int64
            files[key] = StoredFile(fileName: fileName, bytes: size ?? 0, convertedBitRate: nil)
            failures[key] = nil
            saveIndex()
        } catch {
            try? fileManager.removeItem(at: file)
            failures[key] = "Couldn't save the file: \(error.localizedDescription)"
        }
    }

    // MARK: - Index

    private var filesDirectory: URL { directory.appending(path: "Files") }
    private static func indexURL(in directory: URL) -> URL { directory.appending(path: "index.json") }

    private static func loadIndex(from directory: URL) -> BookDownloadIndex {
        guard let data = try? Data(contentsOf: indexURL(in: directory)) else { return BookDownloadIndex() }
        do {
            return try JSONDecoder().decode(BookDownloadIndex.self, from: data)
        } catch {
            logger.error("Book download index unreadable, starting empty: \(String(describing: error), privacy: .public)")
            return BookDownloadIndex()
        }
    }

    private func saveIndex() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(BookDownloadIndex(books: books, files: files))
            try data.write(to: Self.indexURL(in: directory), options: .atomic)
        } catch {
            Self.logger.error("Couldn't save the book download index: \(String(describing: error), privacy: .public)")
        }
    }

    /// `Application Support/BookDownloads`, excluded from iCloud backup like the music downloads.
    public static func applicationSupportDirectory() throws -> URL {
        var directory = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ).appending(path: directoryName)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        return directory
    }
}

extension DownloadedBook {
    var tracks: [AudioTrack] { book.tracks }
}
