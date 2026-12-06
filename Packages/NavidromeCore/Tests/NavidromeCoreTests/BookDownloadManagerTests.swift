import Foundation
import Testing
@testable import NavidromeCore

@MainActor
final class FakeHeaderTransport: HeaderDownloadTransport {
    var onEvent: (@MainActor (DownloadEvent) -> Void)?
    private(set) var started: [(key: String, url: URL, headers: [String: String], cellular: Bool)] = []
    private(set) var canceled: [String] = []
    var systemActive: Set<String> = []
    private let scratch: URL

    init(scratch: URL) { self.scratch = scratch }

    func start(songID: String, from url: URL, allowsCellular: Bool) {
        start(songID: songID, from: url, headers: [:], allowsCellular: allowsCellular)
    }

    func start(songID: String, from url: URL, headers: [String: String], allowsCellular: Bool) {
        started.append((songID, url, headers, allowsCellular))
    }

    func cancel(songID: String) { canceled.append(songID) }
    func activeSongIDs() async -> Set<String> { systemActive }

    func finish(_ key: String, fileExtension: String? = "m4b") {
        let file = scratch.appending(path: UUID().uuidString)
        try? FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        try? Data("audio of \(key)".utf8).write(to: file)
        onEvent?(.finished(songID: key, file: file, fileExtension: fileExtension))
    }
}

@MainActor
struct BookDownloadManagerTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let transport: FakeHeaderTransport
    var cellular = true

    init() {
        transport = FakeHeaderTransport(scratch: directory.appending(path: "scratch"))
    }

    private func manager(cellular: @escaping () -> Bool = { true }, cover: (@MainActor (String) async -> Data?)? = nil) -> BookDownloadManager {
        BookDownloadManager(
            directory: directory, transport: transport,
            downloadURL: { item, track in URL(string: "https://books.example.test/api/items/\(item)/file/\(track.index)/download") },
            authorization: { "Bearer legacy" }, allowsCellular: cellular, fetchCover: cover
        )
    }

    private func book(_ id: String, files: Int) -> Book {
        Book(
            id: id, title: "Book \(id)", authors: ["A"], duration: Double(files) * 100,
            chapters: [BookChapter(id: 0, start: 0, end: Double(files) * 100, title: "All")],
            tracks: (1...files).map { AudioTrack(index: $0, startOffset: Double($0 - 1) * 100, duration: 100, contentPath: "/api/items/\(id)/file/\($0)") },
            hasCover: true
        )
    }

    /// Lets the login be fetched and the downloads start.
    private func settle() async {
        for _ in 0..<5 { await Task.yield() }
    }

    @Test func downloadsStartTwoAtATimeWithTheLoginHeader() async {
        let manager = manager()
        manager.download(book("a", files: 3))
        await settle()
        #expect(transport.started.map(\.key) == ["a|1", "a|2"])
        #expect(transport.started.first?.headers == ["Authorization": "Bearer legacy"])
        #expect(transport.started.first?.url.path == "/api/items/a/file/1/download")
        #expect(manager.state(ofBook: "a") == .downloading(progress: 0))
        transport.finish("a|1")
        await settle()
        #expect(transport.started.map(\.key) == ["a|1", "a|2", "a|3"])
    }

    @Test func aBookIsDoneOnceEveryFileIsThereAndPlaysFromThem() async throws {
        let manager = manager()
        let saved = book("a", files: 2)
        manager.download(saved)
        await settle()
        transport.finish("a|1")
        #expect(manager.state(ofBook: "a") == .downloading(progress: 0.5))
        transport.finish("a|2", fileExtension: "mp3")
        #expect(manager.state(ofBook: "a") == .done)
        let file = try #require(manager.localFile(itemID: "a", track: saved.tracks[1]))
        #expect(file.pathExtension == "mp3")
        #expect(manager.localFile(itemID: "b", track: saved.tracks[1]) == nil)
    }

    @Test func cellularFollowsTheSetting() async {
        let manager = manager(cellular: { false })
        manager.download(book("a", files: 1))
        await settle()
        #expect(transport.started.first?.cellular == false)
    }

    @Test func aFailedFileShowsAndRetryTriesAgain() async {
        let manager = manager()
        manager.download(book("a", files: 1))
        await settle()
        transport.onEvent?(.failed(songID: "a|1", message: "Lost connection."))
        #expect(manager.state(ofBook: "a") == .failed("Lost connection."))
        manager.retryFailed("a")
        await settle()
        #expect(transport.started.count == 2)
    }

    @Test func removingDeletesFilesAndStopsDownloads() async throws {
        let manager = manager()
        let saved = book("a", files: 3)
        manager.download(saved)
        await settle()
        transport.finish("a|1")
        let file = try #require(manager.localFile(itemID: "a", track: saved.tracks[0]))
        manager.remove("a")
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        #expect(Set(transport.canceled) == ["a|2", "a|3"])
        #expect(manager.state(ofBook: "a") == .notDownloaded)
        #expect(manager.books.isEmpty)
        // A file that arrives late is thrown away.
        transport.finish("a|2")
        #expect(manager.localFile(itemID: "a", track: saved.tracks[1]) == nil)
    }

    @Test func theLibrarySurvivesARelaunchWithItsChapters() async throws {
        let first = manager()
        let saved = book("a", files: 1)
        first.download(saved)
        await settle()
        transport.finish("a|1")

        let second = manager()
        let reopened = try #require(second.downloadedBook("a"))
        #expect(reopened.title == "Book a")
        #expect(reopened.chapters.map(\.title) == ["All"])
        #expect(reopened.tracks.first?.contentPath == "/api/items/a/file/1")
        #expect(second.state(ofBook: "a") == .done)
        #expect(second.newestFirst.first?.summary.hasCover == true)
    }

    @Test func resumeKeepsRunningDownloadsAndDropsUnwantedOnes() async {
        let manager = manager()
        manager.download(book("a", files: 1))
        await settle()
        let second = self.manager()
        transport.systemActive = ["a|1", "zzz|1"]
        await second.resume()
        #expect(transport.canceled == ["zzz|1"])
        #expect(second.state(ofBook: "a") == .downloading(progress: 0))
    }

    @Test func theNetworkReturningRestartsFailedFilesWithoutAskingForRetry() async {
        let manager = manager()
        manager.download(book("a", files: 1))
        await settle()
        transport.onEvent?(.failed(songID: "a|1", message: "Lost connection."))
        #expect(manager.state(ofBook: "a") == .failed("Lost connection."))
        await manager.networkBecameAvailable()
        await settle()
        #expect(transport.started.count == 2)
        #expect(manager.state(ofBook: "a") == .downloading(progress: 0))
    }

    @Test func aDownloadTheSystemNoLongerHasIsStartedOverButARunningOneIsLeftAlone() async {
        let manager = manager()
        manager.download(book("a", files: 2))
        await settle()
        // The system lost a|1 but still runs a|2.
        transport.systemActive = ["a|2"]
        await manager.networkBecameAvailable()
        await settle()
        #expect(transport.started.map(\.key) == ["a|1", "a|2", "a|1"])
    }

    @Test func aFileStillWaitingForItsLoginIsNotMistakenForALostOne() async {
        let manager = manager()
        manager.download(book("a", files: 1))
        // No settle: the login header hasn't been fetched, so nothing is handed over yet.
        await manager.networkBecameAvailable()
        await settle()
        #expect(transport.started.map(\.key) == ["a|1"])
    }

    @Test func aDownloadedBooksCoverIsKeptAndRemovedWithIt() async throws {
        let manager = manager(cover: { _ in Data("jpeg".utf8) })
        manager.download(book("a", files: 1))
        await settle()
        let url = try #require(manager.localCover(itemID: "a"))
        #expect(try Data(contentsOf: url) == Data("jpeg".utf8))
        #expect(manager.coverRevision == 1)
        manager.remove("a")
        #expect(manager.localCover(itemID: "a") == nil)
    }

    @Test func aCoverThatCouldntBeFetchedIsTriedAgainAtTheNextResume() async throws {
        var answers: [Data?] = [nil, Data("jpeg".utf8)]
        let manager = manager(cover: { _ in answers.removeFirst() })
        manager.download(book("a", files: 1))
        await settle()
        #expect(manager.localCover(itemID: "a") == nil)
        await manager.resume()
        await settle()
        #expect(manager.localCover(itemID: "a") != nil)
    }

    @Test func aBookWithoutACoverFetchesNothing() async {
        var asked = false
        let manager = manager(cover: { _ in asked = true; return Data("x".utf8) })
        var plain = book("b", files: 1)
        plain.hasCover = false
        manager.download(plain)
        await settle()
        #expect(!asked)
    }
}
