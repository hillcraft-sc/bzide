import Foundation
import Testing
@testable import NavidromeCore

@MainActor
struct WidgetFeedTests {
    private let player = FakeAudioPlayer()
    private static let first = Song(id: "so-1", title: "Karma Police", artist: "Radiohead", coverArtID: "al-ok")
    private static let second = Song(id: "so-2", title: "Idioteque", artist: "Radiohead", coverArtID: "al-kida", isStarred: true)

    private final class Calls: @unchecked Sendable {
        var reloads = 0
        var artwork: [String] = []
        var now = Date(timeIntervalSince1970: 1_000)
        var waits: [TimeInterval] = []
    }

    private func makeEngine() -> PlaybackEngine {
        PlaybackEngine(player: player, session: FakeAudioSession(), nowPlaying: FakeNowPlaying(), urls: FakeStreamURLs(), store: InMemoryQueueStore(), scheduler: FakeScheduler(), network: FakeNetworkMonitor(), scrobbler: FakeScrobbler())
    }

    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "Widget-\(UUID().uuidString)")
    }

    private func feed(
        _ engine: PlaybackEngine, stars: StarModel = StarModel { _, _ in }, store: WidgetSnapshotStore, calls: Calls,
        artwork: @escaping @MainActor (String) -> Data? = { Data("jpeg \($0)".utf8) }
    ) -> WidgetFeed {
        WidgetFeed(
            engine: engine, stars: stars, store: store,
            artwork: { cover in
                calls.artwork.append(cover)
                return artwork(cover)
            },
            reload: { calls.reloads += 1 },
            now: { calls.now },
            sleep: { seconds in await MainActor.run { calls.waits.append(seconds); calls.now = calls.now.addingTimeInterval(seconds) } }
        )
    }

    /// Lets the feed's observation tasks run.
    private func settle(_ feed: WidgetFeed) async {
        for _ in 0..<20 { await Task.yield() }
        await feed.settle()
        for _ in 0..<20 { await Task.yield() }
    }

    @Test func writesWhatsPlayingThenItsCover() async {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        let calls = Calls()
        let engine = makeEngine()
        engine.play(songs: [Self.first, Self.second])
        let widgets = feed(engine, store: store, calls: calls)
        widgets.start()
        // At once, without a cover: it isn't saved yet.
        #expect(store.read() == WidgetSnapshot(title: "Karma Police", subtitle: "Radiohead", isPlaying: true, hasNext: true, isFavorite: false))
        await settle(widgets)
        #expect(calls.artwork == ["al-ok"])
        #expect(store.read()?.coverArtID == "al-ok")
        #expect(store.readArtwork() == Data("jpeg al-ok".utf8))

        engine.next()
        await settle(widgets)
        let snapshot = store.read()
        #expect(snapshot?.title == "Idioteque")
        #expect(snapshot?.isFavorite == true)
        #expect(snapshot?.hasNext == false)
        #expect(snapshot?.coverArtID == "al-kida")
        #expect(store.readArtwork() == Data("jpeg al-kida".utf8))

        engine.pause()
        await settle(widgets)
        #expect(store.read()?.isPlaying == false)
        // The cover isn't fetched again for a pause.
        #expect(calls.artwork == ["al-ok", "al-kida"])
    }

    @Test func aFavoriteChangeIsShown() async {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        let stars = StarModel { _, _ in }
        let engine = makeEngine()
        engine.play(songs: [Self.first])
        let widgets = feed(engine, stars: stars, store: store, calls: Calls())
        widgets.start()
        await settle(widgets)
        #expect(store.read()?.isFavorite == false)
        _ = await stars.set(.song(id: "so-1"), starred: true, fromServer: false)
        await settle(widgets)
        #expect(store.read()?.isFavorite == true)
    }

    @Test func aStationHasNoFavoriteAndNoCoverWithoutArtwork() async {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        let station = RadioStation(id: "rs-1", name: "Night Waves", streamURL: URL(string: "https://stream.example.com/waves")!)
        let engine = makeEngine()
        engine.play(songs: [Song(station: station, stream: station.streamURL)])
        let widgets = feed(engine, store: store, calls: Calls(), artwork: { _ in nil })
        widgets.start()
        await settle(widgets)
        let snapshot = store.read()
        #expect(snapshot?.title == "Night Waves")
        #expect(snapshot?.isLive == true)
        #expect(snapshot?.isFavorite == nil)
        #expect(snapshot?.coverArtID == nil)
    }

    @Test func nothingQueuedIsNoSnapshot() async {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        store.write(WidgetSnapshot(title: "Old", isPlaying: true))
        store.writeArtwork(Data("old".utf8))
        let calls = Calls()
        let widgets = feed(makeEngine(), store: store, calls: calls)
        widgets.start()
        await settle(widgets)
        #expect(store.read() == nil)
        #expect(store.readArtwork() == nil)
        #expect(calls.reloads == 1)
    }

    @Test func reloadsAreSpacedOut() async {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        let calls = Calls()
        let engine = makeEngine()
        engine.play(songs: [Self.first, Self.second])
        let widgets = feed(engine, store: store, calls: calls, artwork: { _ in nil })
        widgets.start()
        #expect(calls.reloads == 1)
        // Several changes within the second: one more reload, once it's up.
        engine.next()
        engine.pause()
        await settle(widgets)
        #expect(calls.reloads == 2)
        #expect(calls.waits == [WidgetFeed.reloadGap])
        #expect(store.read()?.title == "Idioteque")
        #expect(store.read()?.isPlaying == false)
    }

    @Test func noFolderKeepsNothing() {
        let store = WidgetSnapshotStore(directory: nil)
        store.write(WidgetSnapshot(title: "A", isPlaying: false))
        store.writeArtwork(Data("x".utf8))
        #expect(store.read() == nil)
        #expect(store.readArtwork() == nil)
    }

    // MARK: Audiobooks

    private func makeBooks(skipBack: TimeInterval? = nil) -> AudiobookEngine {
        let directory = folder()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let engine = AudiobookEngine(
            player: player, audioSession: FakeAudioSession(), server: FakeAudiobookServer(),
            store: BookProgressStore(fileURL: directory.appending(path: "BookProgress.json")), nowPlaying: FakeNowPlaying(),
            defaults: UserDefaults(suiteName: UUID().uuidString) ?? .standard, clientVersion: "1.2"
        )
        if let skipBack { engine.skipBackInterval = skipBack }
        return engine
    }

    private var book: Book {
        Book(
            id: "b1", title: "Dune", authors: ["Frank Herbert", "A. Reader"], duration: 100,
            tracks: [AudioTrack(index: 1, startOffset: 0, duration: 100, contentPath: "/api/items/b1/file/0")], hasCover: true
        )
    }

    private func bookFeed(
        music: PlaybackEngine?, books: AudiobookEngine, isBookActive: @escaping @MainActor () -> Bool, store: WidgetSnapshotStore, calls: Calls
    ) -> WidgetFeed {
        WidgetFeed(
            music: { music.map { ($0, StarModel { _, _ in }) } }, books: books, isBookActive: isBookActive, store: store,
            artwork: { cover in
                calls.artwork.append(cover)
                return Data("jpeg \(cover)".utf8)
            },
            reload: { calls.reloads += 1 },
            now: { calls.now },
            sleep: { seconds in await MainActor.run { calls.waits.append(seconds); calls.now = calls.now.addingTimeInterval(seconds) } }
        )
    }

    @Test func aBookPlayingShowsItsTitleAuthorSkipsAndCover() async {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        let calls = Calls()
        let books = makeBooks(skipBack: 45)
        books.attach()
        books.open(book)
        books.play()
        await books.settle()
        player.report(.statusChanged(.playing))
        let widgets = bookFeed(music: nil, books: books, isBookActive: { true }, store: store, calls: calls)
        widgets.start()
        await settle(widgets)
        #expect(store.read() == WidgetSnapshot(
            title: "Dune", subtitle: "Frank Herbert, A. Reader", isPlaying: true, coverArtID: "book:b1",
            book: .init(skipBack: 45, skipForward: 30)
        ))
        #expect(calls.artwork == ["book:b1"])
        #expect(store.readArtwork() == Data("jpeg book:b1".utf8))
    }

    @Test func musicStillShowsWhileTheBookIsNotTheOneHoldingThePlayer() async {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        let engine = makeEngine()
        engine.play(songs: [Self.first])
        let books = makeBooks()
        books.open(book)
        let widgets = bookFeed(music: engine, books: books, isBookActive: { false }, store: store, calls: Calls())
        widgets.start()
        #expect(store.read()?.title == "Karma Police")
        #expect(store.read()?.book == nil)
    }

    @Test func aClosedBookLeavesNothingToShowWithoutMusic() async {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        let books = makeBooks()
        let widgets = bookFeed(music: nil, books: books, isBookActive: { true }, store: store, calls: Calls())
        widgets.start()
        #expect(store.read() == nil)
    }

    @Test func aSnapshotWrittenBeforeBooksExistedStillReads() throws {
        let directory = folder()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let old = #"{"title":"Old","isPlaying":true,"isLive":false,"hasNext":false}"#
        try Data(old.utf8).write(to: directory.appending(path: "NowPlaying.json"))
        let read = WidgetSnapshotStore(directory: directory).read()
        #expect(read?.title == "Old")
        #expect(read?.book == nil)
    }
}

/// The app's theme, shared with the widgets.
struct WidgetThemeTests {
    @Test func aThemesColorsAndAccent() {
        let dark = WidgetTheme(palette: .gruvboxDark, accent: RGBColor(0xfe8019))
        #expect(dark.colors == .init(base: 0x282828, surface: 0x3c3836, text: 0xebdbb2, isLight: false))
        #expect(dark.accentLight == 0xfe8019 && dark.accentDark == 0xfe8019)
        // Light themes' tiles are a shade darker than the background.
        let light = WidgetTheme(palette: .gruvboxLight, accent: RGBColor(0xaf3a03))
        #expect(light.colors?.surface == 0xebdbb2)
        #expect(light.colors?.isLight == true)
    }

    @Test func keptInTheSharedFolder() {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WidgetTheme-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = WidgetSnapshotStore(directory: directory)
        #expect(store.readTheme() == nil)
        let system = WidgetTheme(colors: nil, accentLight: 0x9b2d3f, accentDark: 0xe0606f)
        store.writeTheme(system)
        #expect(store.readTheme() == system)
        #expect(WidgetSnapshotStore(directory: nil).readTheme() == nil)
    }
}
