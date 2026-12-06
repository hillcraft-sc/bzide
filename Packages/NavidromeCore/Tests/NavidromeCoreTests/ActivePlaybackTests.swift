import Foundation
import Testing
@testable import NavidromeCore

/// Music and an audiobook share one player, audio session and lock screen.
@MainActor
struct ActivePlaybackTests {
    let player = FakeAudioPlayer()
    let session = FakeAudioSession()
    let nowPlaying = FakeNowPlaying()
    let music: PlaybackEngine
    let books: AudiobookEngine
    let router: ActivePlayback
    let songs = (1...3).map { Song(id: "so-\($0)", title: "Song \($0)", duration: 200) }

    init() {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        music = PlaybackEngine(
            player: player, session: session, nowPlaying: nowPlaying, urls: FakeStreamURLs(), store: InMemoryQueueStore(),
            scheduler: FakeScheduler(), network: FakeNetworkMonitor(), scrobbler: FakeScrobbler()
        )
        books = AudiobookEngine(
            player: player, audioSession: session, server: FakeAudiobookServer(),
            store: BookProgressStore(fileURL: directory.appending(path: "BookProgress.json")), nowPlaying: nowPlaying,
            defaults: UserDefaults(suiteName: UUID().uuidString) ?? .standard, clientVersion: "1.2"
        )
        router = ActivePlayback(music: music, books: books)
    }

    func book() -> Book {
        Book(
            id: "book-1", title: "A Book", duration: 100,
            tracks: [AudioTrack(index: 1, startOffset: 0, duration: 100, contentPath: "/api/items/book-1/file/0")]
        )
    }

    func playBook() async {
        books.open(book())
        books.play()
        await books.settle()
    }

    @Test func musicHoldsEverythingAtLaunch() {
        #expect(router.source == .music)
    }

    @Test func startingABookPausesMusicAndTakesTheLockScreen() async {
        music.play(songs: songs)
        #expect(player.isPlaying)
        await playBook()
        #expect(router.source == .book)
        #expect(music.status == .paused)
        // The player now holds the book's file, not the song.
        #expect(player.loaded.first?.url.path == "/api/items/book-1/file/0")
        #expect(nowPlaying.latest?.title == "A Book")
        // Lock screen buttons go to the book.
        nowPlaying.send(.skip(by: 30))
        #expect(books.position == 30)
        #expect(music.position == 0)
    }

    @Test func startingMusicPausesTheBookAndKeepsItsPlace() async {
        await playBook()
        player.report(.timeChanged(42))
        music.play(songs: songs)
        #expect(router.source == .music)
        #expect(books.status == .paused)
        #expect(books.position == 42)
        #expect(player.loaded.first?.url.path != "/api/items/book-1/file/0")
        #expect(nowPlaying.latest?.title == "Song 1")
        // Skip buttons now do nothing to the book.
        nowPlaying.send(.skip(by: 30))
        #expect(books.position == 42)
    }

    @Test func resumingTheBookReloadsItAtItsPlace() async {
        await playBook()
        player.report(.timeChanged(42))
        music.play(songs: songs)
        books.play()
        await books.settle()
        #expect(router.source == .book)
        #expect(music.status == .paused)
        #expect(player.setItemsCalls.last?.startPosition == 42)
        #expect(player.setItemsCalls.last?.items.first?.url.path == "/api/items/book-1/file/0")
    }

    @Test func resumingMusicReloadsItsQueueAtItsPlace() async {
        music.play(songs: songs)
        player.report(.timeChanged(30))
        await playBook()
        music.play()
        #expect(router.source == .music)
        #expect(books.status == .paused)
        #expect(player.setItemsCalls.last?.startPosition == 30)
        #expect(player.setItemsCalls.last?.items.first?.url.path.contains("so-1") == true || player.setItemsCalls.last?.items.first?.url.query?.contains("so-1") == true)
        #expect(player.isPlaying)
    }

    @Test func bookAndMusicEventsDontCrossOver() async {
        music.play(songs: songs)
        await playBook()
        // The player's reports belong to the book now.
        player.report(.timeChanged(10))
        #expect(books.position == 10)
        #expect(music.position == 0)
        player.report(.reachedEnd)
        #expect(music.queue.current?.song.id == "so-1")
    }

    @Test func aPhoneCallOnlyAffectsTheActiveSource() async {
        music.play(songs: songs)
        await playBook()
        session.report(.interruptionBegan)
        #expect(!player.isPlaying)
        session.report(.interruptionEnded(shouldResume: true))
        await books.settle()
        #expect(player.isPlaying)
        #expect(router.source == .book)
        #expect(music.status == .paused)
    }

    @Test func switchingBackAndForthManyTimesStaysConsistent() async {
        music.play(songs: songs)
        for _ in 0..<3 {
            await playBook()
            music.play()
            books.play()
            await books.settle()
        }
        music.play()
        #expect(router.source == .music)
        #expect(books.status == .paused)
        #expect(music.status.isActive)
        #expect(nowPlaying.latest?.title == "Song 1")
    }

    // MARK: Without a music server

    private func booksOnly() -> (ActivePlayback, AudiobookEngine) {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let engine = AudiobookEngine(
            player: player, audioSession: session, server: FakeAudiobookServer(),
            store: BookProgressStore(fileURL: directory.appending(path: "BookProgress.json")), nowPlaying: nowPlaying,
            defaults: UserDefaults(suiteName: UUID().uuidString) ?? .standard, clientVersion: "1.2"
        )
        return (ActivePlayback(music: nil, books: engine), engine)
    }

    @Test func withNoMusicServerTheBookHoldsTheLockScreenAtLaunch() async {
        let (router, engine) = booksOnly()
        #expect(router.source == .book)
        engine.open(book())
        engine.play()
        await engine.settle()
        nowPlaying.send(.skip(by: 30))
        #expect(engine.position == 30)
    }

    @Test func connectingMusicWhileABookPlaysLeavesTheBookInCharge() async {
        let (router, engine) = booksOnly()
        engine.open(book())
        engine.play()
        await engine.settle()
        router.setMusic(music)
        #expect(router.source == .book)
        nowPlaying.send(.skip(by: 30))
        #expect(engine.position == 30)
        // Music takes over when it plays.
        music.play(songs: songs)
        #expect(router.source == .music)
        #expect(engine.status == .paused)
    }

    @Test func signingOutOfMusicLeavesTheBooksInCharge() async {
        await playBook()
        music.play(songs: songs)
        #expect(router.source == .music)
        router.setMusic(nil)
        #expect(router.source == .book)
        nowPlaying.send(.skip(by: 10))
        #expect(books.position >= 10)
    }

    @Test func connectingMusicWithNoBookOpenMakesMusicTheHolder() {
        let (router, _) = booksOnly()
        #expect(router.source == .book)
        router.setMusic(music)
        #expect(router.source == .music)
        music.play(songs: songs)
        #expect(player.isPlaying)
        #expect(nowPlaying.latest?.title == "Song 1")
    }
}
