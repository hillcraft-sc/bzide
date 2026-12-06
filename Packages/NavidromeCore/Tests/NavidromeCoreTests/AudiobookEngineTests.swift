import Foundation
import Testing
@testable import NavidromeCore

@MainActor
struct AudiobookEngineTests {
    let player = FakeAudioPlayer()
    let session = FakeAudioSession()
    let server = FakeAudiobookServer()
    let nowPlaying = FakeNowPlaying()
    let store: BookProgressStore
    let defaults: UserDefaults
    let engine: AudiobookEngine
    let scheduler = FakeScheduler()
    let network = FakeNetworkMonitor()
    let clock = Box(Date(timeIntervalSince1970: 1_800_000_000))

    /// A mutable value the engine's clock reads.
    final class Box { var value: Date; init(_ value: Date) { self.value = value } }

    init() {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = BookProgressStore(fileURL: directory.appending(path: "BookProgress.json"))
        defaults = UserDefaults(suiteName: UUID().uuidString) ?? .standard
        let clock = clock
        engine = AudiobookEngine(
            player: player, audioSession: session, server: server, store: store, nowPlaying: nowPlaying, defaults: defaults,
            clientVersion: "1.2", now: { clock.value }, scheduler: scheduler, network: network
        )
        engine.attach()
    }

    /// Three files of 100 seconds, with chapters at 0, 120 and 250.
    func threeFileBook(progress: BookProgress? = nil) -> Book {
        Book(
            id: "book-1", title: "Three Files", authors: ["Author"], duration: 300,
            chapters: [
                BookChapter(id: 0, start: 0, end: 120, title: "One"),
                BookChapter(id: 1, start: 120, end: 250, title: "Two"),
                BookChapter(id: 2, start: 250, end: 300, title: "Three"),
            ],
            tracks: (0..<3).map {
                AudioTrack(index: $0 + 1, startOffset: Double($0) * 100, duration: 100, contentPath: "/api/items/book-1/file/\($0)")
            },
            progress: progress
        )
    }

    /// Plays and lets the start-up finish.
    func startPlaying() async {
        engine.play()
        await engine.settle()
    }

    /// The player reports `seconds` into the current file, one second at a time.
    func listen(seconds: Int, from start: TimeInterval) {
        for step in 1...seconds { player.report(.timeChanged(start + Double(step))) }
    }

    // MARK: Where a book starts

    @Test func aNewBookStartsAtTheBeginning() {
        engine.open(threeFileBook())
        #expect(engine.position == 0)
        #expect(engine.status == .paused)
    }

    @Test func theNewerOfThisDeviceAndTheServerWins() {
        store.save(LocalBookPosition(itemID: "book-1", position: 40, duration: 300, updatedAt: Date(timeIntervalSince1970: 2_000)))
        let older = BookProgress(itemID: "book-1", currentTime: 90, duration: 300, lastUpdate: Date(timeIntervalSince1970: 1_000))
        engine.open(threeFileBook(progress: older))
        #expect(engine.position == 40)
        engine.stop()
        // Letting go of a book saves its place with today's date; put it back.
        store.save(LocalBookPosition(itemID: "book-1", position: 40, duration: 300, updatedAt: Date(timeIntervalSince1970: 2_000)))

        let newer = BookProgress(itemID: "book-1", currentTime: 90, duration: 300, lastUpdate: Date(timeIntervalSince1970: 3_000))
        engine.open(threeFileBook(progress: newer))
        #expect(engine.position == 90)
    }

    @Test func aFinishedBookStartsOver() {
        let finished = BookProgress(itemID: "book-1", currentTime: 300, duration: 300, isFinished: true, lastUpdate: Date(timeIntervalSince1970: 3_000))
        engine.open(threeFileBook(progress: finished))
        #expect(engine.position == 0)
    }

    @Test func playingABookOpensItAndStartsWhereItWasLeftOrAtAChapter() async {
        store.save(LocalBookPosition(itemID: "book-1", position: 40, duration: 300, updatedAt: clock.value))
        #expect(engine.resumePosition(of: threeFileBook()) == 40)
        engine.play(threeFileBook())
        await engine.settle()
        #expect(engine.book?.id == "book-1")
        #expect(player.setItemsCalls.last?.startPosition == 40)
        engine.stop()

        engine.play(threeFileBook(), from: 250)
        await engine.settle()
        #expect(player.setItemsCalls.last?.items.first?.url.path == "/api/items/book-1/file/2")
        #expect(player.setItemsCalls.last?.startPosition == 50)
    }

    @Test func aDownloadedFilePlaysFromTheDeviceWithoutALogin() async {
        let local = URL(filePath: "/var/mobile/BookDownloads/Files/book-1-2.m4b")
        engine.localFile = { _, track in track.index == 2 ? local : nil }
        engine.open(threeFileBook())
        await startPlaying()
        // Track 1 isn't saved (it streams); track 2 is.
        let items = player.setItemsCalls.last?.items ?? []
        #expect(items.first?.url.path == "/api/items/book-1/file/0")
        #expect(items.first?.headers.isEmpty == false)
        engine.seek(to: 150)
        await engine.settle()
        let second = player.setItemsCalls.last?.items.first
        #expect(second?.url == local)
        #expect(second?.headers.isEmpty == true)
    }

    // MARK: Skip lengths

    @Test func skipLengthsAreSavedAndShownOnTheLockScreen() async {
        engine.open(threeFileBook())
        await startPlaying()
        engine.skipBackInterval = 45
        engine.skipForwardInterval = 90
        #expect(defaults.double(forKey: AudiobookEngine.skipBackKey) == 45)
        #expect(nowPlaying.latest?.skipBackInterval == 45)
        #expect(nowPlaying.latest?.skipForwardInterval == 90)
        engine.seek(to: 10)
        engine.skipForward()
        #expect(engine.position == 100)
        engine.skipBack()
        #expect(engine.position == 55)
    }

    @Test func aSavedValueOutsideTheChoicesIsStillOffered() {
        #expect(AudiobookEngine.choices(AudiobookEngine.skipBackChoices, including: 15) == AudiobookEngine.skipBackChoices)
        #expect(AudiobookEngine.choices(AudiobookEngine.skipBackChoices, including: 20) == [10, 15, 20, 30, 45, 60])
    }

    // MARK: Network recovery

    /// The entry the player is playing now.
    func currentEntry() -> QueueEntry.ID? { player.setItemsCalls.last?.items.first?.entryID }

    @Test func aFileThatFailsWhileListeningIsRetriedAtTheSamePlace() async throws {
        engine.open(threeFileBook())
        await startPlaying()
        listen(seconds: 30, from: 0)
        let entry = try #require(currentEntry())
        player.report(.itemFailed(entry, message: "The network connection was lost."))
        #expect(engine.isReconnecting)
        #expect(engine.isPlaying)
        #expect(scheduler.pendingDelays == [.seconds(1)])
        let loads = player.setItemsCalls.count
        scheduler.fireNext()
        #expect(!engine.isReconnecting)
        #expect(player.setItemsCalls.count == loads + 1)
        #expect(player.setItemsCalls.last?.startPosition == 30)
        #expect(player.isPlaying)
        #expect(engine.failure == nil)
    }

    @Test func retriesWaitLongerThenGiveUpWithAMessage() async throws {
        engine.open(threeFileBook())
        await startPlaying()
        for expected in [Duration.seconds(1), .seconds(2), .seconds(4)] {
            player.report(.itemFailed(try #require(currentEntry()), message: "Lost"))
            #expect(scheduler.pendingDelays == [expected])
            scheduler.fireNext()
        }
        player.report(.itemFailed(try #require(currentEntry()), message: "Lost"))
        #expect(!engine.isReconnecting)
        #expect(!engine.isPlaying)
        #expect(engine.failure == "Lost")
        #expect(scheduler.pendingDelays.isEmpty)
    }

    @Test func theNetworkReturningRetriesAtOnce() async throws {
        engine.open(threeFileBook())
        await startPlaying()
        listen(seconds: 5, from: 0)
        player.report(.itemFailed(try #require(currentEntry()), message: "Lost"))
        let loads = player.setItemsCalls.count
        network.becomeAvailable()
        #expect(player.setItemsCalls.count == loads + 1)
        #expect(!engine.isReconnecting)
        #expect(scheduler.pendingDelays.isEmpty)
    }

    @Test func afterGivingUpTheNetworkReturningPlaysAgainFromTheSamePlace() async throws {
        engine.open(threeFileBook())
        await startPlaying()
        listen(seconds: 20, from: 0)
        for _ in 0..<3 {
            player.report(.itemFailed(try #require(currentEntry()), message: "Lost"))
            scheduler.fireNext()
        }
        player.report(.itemFailed(try #require(currentEntry()), message: "Lost"))
        #expect(engine.failure != nil)
        network.becomeAvailable()
        await engine.settle()
        #expect(engine.failure == nil)
        #expect(engine.isPlaying)
        #expect(player.setItemsCalls.last?.startPosition == 20)
    }

    @Test func pausingWhileReconnectingStopsTheRetries() async throws {
        engine.open(threeFileBook())
        await startPlaying()
        player.report(.itemFailed(try #require(currentEntry()), message: "Lost"))
        engine.pause()
        #expect(!engine.isReconnecting)
        #expect(scheduler.pendingDelays.isEmpty)
        let loads = player.setItemsCalls.count
        network.becomeAvailable()
        #expect(player.setItemsCalls.count == loads)
        #expect(!engine.isPlaying)
    }

    @Test func aFailureWhileNotListeningJustShowsTheMessage() async throws {
        engine.open(threeFileBook())
        await startPlaying()
        let entry = try #require(currentEntry())
        engine.pause()
        player.report(.itemFailed(entry, message: "Lost"))
        #expect(engine.failure == "Lost")
        #expect(scheduler.pendingDelays.isEmpty)
    }

    @Test func aStallThatDoesntClearIsReloadedAfterTheGracePeriod() async throws {
        engine.open(threeFileBook())
        await startPlaying()
        let entry = try #require(currentEntry())
        player.report(.statusChanged(.buffering))
        player.report(.stalled(entry))
        #expect(scheduler.pendingDelays == [.seconds(10)])
        scheduler.fireNext()
        #expect(engine.isReconnecting)
        #expect(scheduler.pendingDelays == [.seconds(1)])
    }

    @Test func aStallThatClearsItselfIsLeftAlone() async throws {
        engine.open(threeFileBook())
        await startPlaying()
        player.report(.statusChanged(.buffering))
        player.report(.stalled(try #require(currentEntry())))
        player.report(.statusChanged(.playing))
        scheduler.fireNext()
        #expect(!engine.isReconnecting)
        #expect(scheduler.pendingDelays.isEmpty)
    }

    @Test func aFailedNextFileIsReplacedWhileTheCurrentOnePlays() async throws {
        engine.open(threeFileBook())
        await startPlaying()
        let second = try #require(player.setItemsCalls.last?.items.last?.entryID)
        player.report(.itemFailed(second, message: "Lost"))
        #expect(!engine.isReconnecting)
        #expect(scheduler.pendingDelays == [.seconds(1)])
        scheduler.fireNext()
        #expect(player.replacedUpcoming.count == 1)
        #expect(player.replacedUpcoming.first?.url.path == "/api/items/book-1/file/1")
    }

    @Test func aFailureFromAnOldLoadIsIgnored() async throws {
        engine.open(threeFileBook())
        await startPlaying()
        let old = try #require(currentEntry())
        engine.seek(to: 250)
        await engine.settle()
        player.report(.itemFailed(old, message: "Lost"))
        #expect(!engine.isReconnecting)
        #expect(engine.failure == nil)
    }

    @Test func sustainedPlaybackAfterARetryRestoresTheRetryBudget() async throws {
        engine.open(threeFileBook())
        await startPlaying()
        player.report(.itemFailed(try #require(currentEntry()), message: "Lost"))
        scheduler.fireNext()
        listen(seconds: 12, from: 0)
        player.report(.itemFailed(try #require(currentEntry()), message: "Lost"))
        // Back to the first, shortest wait.
        #expect(scheduler.pendingDelays == [.seconds(1)])
    }

    // MARK: Sleep timer

    @Test func theSleepTimerCanStopAtTheEndOfAChapter() async {
        let target = BookSleepTarget(engine: engine)
        #expect(target.currentEntryID == nil)
        engine.open(threeFileBook())
        await startPlaying()
        let first = target.currentEntryID
        #expect(target.duration == 120)
        // Stable while in the chapter; a different one in the next chapter.
        #expect(target.currentEntryID == first)
        engine.seek(to: 130)
        #expect(target.currentEntryID != first)
        #expect(target.position == 10)
        #expect(target.duration == 130)

        target.outputVolume = 0.4
        #expect(player.volume == 0.4)
        // The listener's own level multiplies with a fade, and a fade back to 1 keeps it.
        engine.userVolume = 0.5
        #expect(abs(player.volume - 0.2) < 0.0001)
        target.outputVolume = 1
        #expect(player.volume == 0.5)
        engine.userVolume = 1
        target.pause()
        #expect(!engine.isPlaying)
    }

    @Test func endOfChapterPausesWhenTheNextChapterBegins() async {
        let target = BookSleepTarget(engine: engine)
        engine.open(threeFileBook())
        await startPlaying()
        engine.seek(to: 118)
        let timer = SleepTimer(target: target, ticksItself: false)
        timer.startEndOfSong()
        timer.tick()
        // The book plays on into the next chapter.
        engine.seek(to: 121)
        timer.tick()
        #expect(timer.mode == nil)
        #expect(!engine.isPlaying)
    }

    // MARK: Loading and playing

    @Test func playingResumesInTheRightFileAtTheRightOffset() async {
        store.save(LocalBookPosition(itemID: "book-1", position: 120, duration: 300, updatedAt: clock.value))
        engine.open(threeFileBook())
        await startPlaying()
        #expect(player.setItemsCalls.count == 1)
        let call = player.setItemsCalls[0]
        // 120 s is 20 s into the second file; the third is queued behind it.
        #expect(call.startPosition == 20)
        #expect(call.items.map(\.url.path) == ["/api/items/book-1/file/1", "/api/items/book-1/file/2"])
        #expect(call.items.allSatisfy { $0.headers["Authorization"] == "Bearer stream-token" })
        #expect(player.isPlaying)
        #expect(engine.status == .playing)
        #expect(session.activationCount == 1)
    }

    @Test func theNextFileIsQueuedWhenTheCurrentOneStarts() async {
        engine.open(threeFileBook())
        await startPlaying()
        #expect(player.loaded.count == 2)
        let second = player.loaded[1].entryID
        player.report(.currentItemChanged(second))
        #expect(player.loaded.count == 3)
        #expect(player.loaded[2].url.path == "/api/items/book-1/file/2")
        // On the last file there's nothing more to queue.
        player.report(.currentItemChanged(player.loaded[2].entryID))
        #expect(player.loaded.count == 3)
    }

    @Test func positionIsTheFilesOffsetPlusTimeIntoIt() async {
        engine.open(threeFileBook())
        await startPlaying()
        player.report(.timeChanged(30))
        #expect(engine.position == 30)
        player.report(.currentItemChanged(player.loaded[1].entryID))
        player.report(.timeChanged(5))
        #expect(engine.position == 105)
    }

    @Test func theChapterFollowsThePosition() async {
        engine.open(threeFileBook())
        #expect(engine.currentChapter?.title == "One")
        engine.seek(to: 130)
        #expect(engine.currentChapter?.title == "Two")
        engine.seek(to: 300)
        #expect(engine.currentChapter?.title == "Three")
    }

    @Test func aFailedAudioSessionShowsWhyAndDoesNotPlay() async {
        session.activationError = AudioSessionError(message: "Busy")
        engine.open(threeFileBook())
        await startPlaying()
        #expect(engine.failure == "Busy")
        #expect(!player.isPlaying)
        #expect(engine.status == .paused)
    }

    // MARK: Seeking and skipping

    @Test func skippingMovesByTheIntervalsAndStaysInsideTheBook() async {
        engine.open(threeFileBook())
        await startPlaying()
        engine.skipBack()
        #expect(engine.position == 0)
        engine.skipForward()
        #expect(engine.position == 30)
        engine.skip(by: 10_000)
        #expect(engine.position == 300)
    }

    @Test func seekingWithinTheFileTellsThePlayerTheOffsetInIt() async {
        engine.open(threeFileBook())
        await startPlaying()
        engine.seek(to: 60)
        #expect(player.seeks == [60])
        #expect(player.setItemsCalls.count == 1)
    }

    @Test func seekingIntoAnotherFileReloadsAndKeepsPlaying() async {
        engine.open(threeFileBook())
        await startPlaying()
        engine.seek(to: 250)
        #expect(player.setItemsCalls.count == 2)
        #expect(player.setItemsCalls[1].startPosition == 50)
        #expect(player.setItemsCalls[1].items.first?.url.path == "/api/items/book-1/file/2")
        #expect(player.isPlaying)
    }

    @Test func seekingWhilePausedOnlyMovesThePlace() {
        engine.open(threeFileBook())
        engine.seek(to: 180)
        #expect(engine.position == 180)
        #expect(player.setItemsCalls.isEmpty)
        #expect(store.position(for: "book-1")?.position == 180)
    }

    @Test func chapterButtonsMoveBetweenChapters() async {
        engine.open(threeFileBook())
        engine.seek(to: 130)
        engine.nextChapter()
        #expect(engine.position == 250)
        engine.nextChapter()
        #expect(engine.position == 250)
        // Just into a chapter, back goes to the one before; later, to its own start.
        engine.seek(to: 252)
        engine.previousChapter()
        #expect(engine.position == 120)
        engine.seek(to: 200)
        engine.previousChapter()
        #expect(engine.position == 120)
        engine.seek(to: 10)
        engine.previousChapter()
        #expect(engine.position == 0)
    }

    // MARK: Speed

    @Test func speedIsClampedAppliedAndRemembered() async {
        engine.rate = 1.5
        #expect(player.rate == 1.5)
        engine.rate = 9
        #expect(engine.rate == 3)
        engine.rate = 0.1
        #expect(engine.rate == 0.5)
        engine.rate = 1.25
        let again = AudiobookEngine(player: player, audioSession: session, server: server, store: store, defaults: defaults, clientVersion: "1.2")
        #expect(again.rate == 1.25)
    }

    @Test func loadingAppliesTheSpeedToThePlayer() async {
        engine.rate = 2
        engine.open(threeFileBook())
        await startPlaying()
        #expect(player.rate == 2)
    }

    @Test func skipIntervalsAreRemembered() {
        engine.skipBackInterval = 10
        engine.skipForwardInterval = 45
        let again = AudiobookEngine(player: player, audioSession: session, server: server, store: store, defaults: defaults, clientVersion: "1.2")
        #expect(again.skipBackInterval == 10)
        #expect(again.skipForwardInterval == 45)
    }

    // MARK: Saving and reporting

    @Test func thePlaceIsSavedEveryTenSecondsAndOnPause() async {
        engine.open(threeFileBook())
        await startPlaying()
        listen(seconds: 9, from: 0)
        #expect(store.position(for: "book-1") == nil)
        listen(seconds: 1, from: 9)
        #expect(store.position(for: "book-1")?.position == 10)
        listen(seconds: 3, from: 10)
        engine.pause()
        #expect(store.position(for: "book-1")?.position == 13)
    }

    @Test func listeningIsReportedEveryTwentySecondsAndOnPause() async {
        engine.open(threeFileBook())
        await startPlaying()
        listen(seconds: 19, from: 0)
        await engine.settle()
        #expect(await server.syncs.isEmpty)
        listen(seconds: 1, from: 19)
        await engine.settle()
        #expect(await server.syncs == [.init(session: "session-1", currentTime: 20, timeListened: 20)])
        listen(seconds: 5, from: 20)
        engine.pause()
        await engine.settle()
        #expect(await server.syncs.last == .init(session: "session-1", currentTime: 25, timeListened: 5))
        // One session for the whole sitting.
        #expect(await server.startedItems == ["book-1"])
    }

    @Test func fasterListeningStillCountsRealSeconds() async {
        engine.rate = 2
        engine.open(threeFileBook())
        await startPlaying()
        // 40 book seconds at double speed is 20 seconds of listening.
        listen(seconds: 40, from: 0)
        await engine.settle()
        let report = await server.syncs.first
        #expect(report?.timeListened == 20)
        #expect(report?.currentTime == 40)
    }

    @Test func aJumpIsNotListening() async {
        engine.open(threeFileBook())
        await startPlaying()
        player.report(.timeChanged(80))
        engine.pause()
        await engine.settle()
        #expect(await server.syncs.first?.timeListened == 0)
    }

    @Test func letGoOfABookClosesItsSession() async {
        engine.open(threeFileBook())
        await startPlaying()
        listen(seconds: 6, from: 0)
        engine.stop()
        await engine.settle()
        #expect(await server.closes == [.init(session: "session-1", currentTime: 6, timeListened: 6)])
        #expect(engine.book == nil)
    }

    @Test func openingAnotherBookClosesTheFirst() async {
        engine.open(threeFileBook())
        await startPlaying()
        listen(seconds: 3, from: 0)
        var other = threeFileBook()
        other.id = "book-2"
        engine.open(other)
        await engine.settle()
        #expect(await server.closes.map(\.session) == ["session-1"])
        #expect(engine.book?.id == "book-2")
    }

    @Test func aSessionTheServerDroppedIsReopenedOnTheNextReport() async {
        engine.open(threeFileBook())
        await startPlaying()
        await server.failNextSync(with: .notFound)
        listen(seconds: 20, from: 0)
        await engine.settle()
        #expect(await server.syncs.isEmpty)
        listen(seconds: 20, from: 20)
        await engine.settle()
        #expect(await server.startedItems.count == 2)
        // The listening the failed report carried goes with the next one.
        #expect(await server.syncs == [.init(session: "session-2", currentTime: 40, timeListened: 40)])
    }

    @Test func listeningWithoutTheServerIsKeptAndSentLater() async {
        await server.setReachable(false)
        engine.open(threeFileBook())
        await startPlaying()
        listen(seconds: 25, from: 0)
        engine.stop()
        await engine.settle()
        #expect(store.pendingSessions.count == 1)
        let pending = store.pendingSessions[0]
        #expect(pending.itemID == "book-1")
        #expect(pending.timeListened == 25)
        #expect(pending.startTime == 0)
        #expect(pending.currentTime == 25)
        #expect(store.position(for: "book-1")?.position == 25)

        await server.setReachable(true)
        engine.open(threeFileBook())
        await engine.settle()
        #expect(await server.uploads.map(\.id) == [pending.id])
        #expect(store.pendingSessions.isEmpty)
    }

    @Test func theEndOfTheBookIsMarkedFinishedAndReported() async {
        engine.open(threeFileBook())
        await startPlaying()
        listen(seconds: 4, from: 0)
        player.report(.reachedEnd)
        await engine.settle()
        #expect(engine.position == 300)
        #expect(engine.status == .paused)
        #expect(store.position(for: "book-1")?.isFinished == true)
        #expect(await server.closes.last?.currentTime == 300)
        // Playing it again starts over.
        await startPlaying()
        #expect(player.setItemsCalls.last?.startPosition == 0)
        #expect(player.setItemsCalls.last?.items.first?.url.path == "/api/items/book-1/file/0")
    }

    // MARK: Lock screen

    @Test func theLockScreenShowsTheChapterAndTheWholeBook() async {
        var book = threeFileBook()
        book.hasCover = true
        engine.open(book)
        engine.seek(to: 130)
        let info = nowPlaying.latest
        #expect(info?.title == "Two")
        #expect(info?.album == "Three Files")
        #expect(info?.artist == "Author")
        #expect(info?.coverArtID == "book:book-1")
        #expect(info?.duration == 300)
        #expect(info?.elapsed == 130)
        #expect(info?.isPlaying == false)
        #expect(info?.skipBackInterval == 15)
        #expect(info?.skipForwardInterval == 30)
        #expect(info?.hasNext == true)
        await startPlaying()
        #expect(nowPlaying.latest?.isPlaying == true)
    }

    @Test func theLockScreenFollowsSpeedAndChapterChanges() async {
        engine.open(threeFileBook())
        await startPlaying()
        engine.rate = 1.5
        #expect(nowPlaying.latest?.rate == 1.5)
        // Listening across into the second chapter changes the title.
        player.report(.timeChanged(119))
        player.report(.timeChanged(121))
        #expect(nowPlaying.latest?.title == "Two")
    }

    @Test func theLockScreenIsClearedWhenTheBookIsStopped() {
        engine.open(threeFileBook())
        engine.stop()
        #expect(nowPlaying.latest == nil)
        #expect(!nowPlaying.updates.isEmpty)
    }

    @Test func lockScreenButtonsDriveTheEngine() async {
        engine.open(threeFileBook())
        nowPlaying.send(.play)
        await engine.settle()
        #expect(player.isPlaying)
        nowPlaying.send(.skip(by: 30))
        #expect(engine.position == 30)
        nowPlaying.send(.skip(by: -15))
        #expect(engine.position == 15)
        nowPlaying.send(.seek(to: 200))
        #expect(engine.position == 200)
        nowPlaying.send(.setRate(2))
        #expect(engine.rate == 2)
        nowPlaying.send(.next)
        #expect(engine.position == 250)
        nowPlaying.send(.previous)
        #expect(engine.position == 120)
        nowPlaying.send(.pause)
        #expect(!player.isPlaying)
        nowPlaying.send(.togglePlayPause)
        await engine.settle()
        #expect(player.isPlaying)
    }

    // MARK: Interruptions and routes

    @Test func aPhoneCallPausesAndResumesWhenTheSystemSaysTo() async {
        engine.open(threeFileBook())
        await startPlaying()
        session.report(.interruptionBegan)
        #expect(!player.isPlaying)
        session.report(.interruptionEnded(shouldResume: true))
        await engine.settle()
        #expect(player.isPlaying)
    }

    @Test func anInterruptionWithoutShouldResumeStaysPaused() async {
        engine.open(threeFileBook())
        await startPlaying()
        session.report(.interruptionBegan)
        session.report(.interruptionEnded(shouldResume: false))
        await engine.settle()
        #expect(!player.isPlaying)
    }

    @Test func unpluggingHeadphonesPausesForGood() async {
        engine.open(threeFileBook())
        await startPlaying()
        session.report(.outputDeviceLost)
        session.report(.interruptionEnded(shouldResume: true))
        await engine.settle()
        #expect(!player.isPlaying)
    }

    @Test func resettingTheAudioServicesRebuildsAndKeepsPlaying() async {
        engine.open(threeFileBook())
        await startPlaying()
        listen(seconds: 7, from: 0)
        session.report(.mediaServicesLost)
        session.report(.mediaServicesReset)
        await engine.settle()
        #expect(player.rebuildCount == 1)
        #expect(player.isPlaying)
        #expect(player.setItemsCalls.last?.startPosition == 7)
    }

    @Test func aPlayerFailureStopsWithAMessageOnceTheRetriesRunOut() async {
        engine.open(threeFileBook())
        await startPlaying()
        for _ in 0..<3 {
            player.report(.itemFailed(player.loaded[0].entryID, message: "Not allowed"))
            scheduler.fireNext()
        }
        player.report(.itemFailed(player.loaded[0].entryID, message: "Not allowed"))
        #expect(engine.failure == "Not allowed")
        #expect(engine.status == .paused)
    }

    // MARK: A car connecting

    @Test func aPlayRightAfterACarConnectsIsIgnored() async {
        engine.open(threeFileBook())
        session.report(.autoplayDeviceConnected)
        nowPlaying.send(.play)
        await engine.settle()
        #expect(engine.status != .playing)
        #expect(player.loaded.isEmpty)
        // A person pressing play a while later is heard.
        clock.value = clock.value.addingTimeInterval(ConnectionPlayGuard.window + 1)
        nowPlaying.send(.play)
        await engine.settle()
        #expect(!player.loaded.isEmpty)
    }

    @Test func theCarPlayScreenConnectingStartsTheSameWindowAndTheSettingLiftsIt() async {
        engine.open(threeFileBook())
        engine.carPlayConnected()
        nowPlaying.send(.togglePlayPause)
        await engine.settle()
        #expect(player.loaded.isEmpty)
        engine.playsWhenDeviceConnects = { true }
        nowPlaying.send(.play)
        await engine.settle()
        #expect(!player.loaded.isEmpty)
    }

    @Test func pausingAndSkippingAreNeverHeldBackByTheWindow() async {
        engine.open(threeFileBook())
        await startPlayingForGuard()
        session.report(.autoplayDeviceConnected)
        nowPlaying.send(.skip(by: 30))
        #expect(engine.position == 30)
        nowPlaying.send(.pause)
        #expect(engine.status == .paused)
    }

    private func startPlayingForGuard() async {
        engine.play()
        await engine.settle()
    }
}
