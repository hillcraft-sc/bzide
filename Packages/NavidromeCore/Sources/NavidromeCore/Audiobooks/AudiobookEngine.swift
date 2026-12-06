import Foundation
import Observation
import os

/// Plays one audiobook at a time on the shared `AudioPlayer`.
///
/// A book is one or more audio files, but the listener sees one long timeline:
/// `position` counts seconds from the start of the book, and the engine turns
/// that into a file and an offset. It keeps no queue, shuffle, repeat or
/// scrobbling (those are music), and it never touches the music engine; which
/// of the two is active is decided above both.
///
/// Where the listener is gets saved on this device every 10 seconds of
/// playback and on pause, and reported to the server (as a play session) every
/// 20 seconds of listening, on pause, and at the end. Without the server, the
/// listening is kept and sent later.
@MainActor
@Observable
public final class AudiobookEngine {
    public private(set) var book: Book?
    public private(set) var status: PlayerStatus = .paused
    /// Seconds from the start of the book.
    public private(set) var position: TimeInterval = 0
    /// Why the last play attempt failed, until the next one.
    public private(set) var failure: String?
    /// The stream dropped and the engine is waiting to try again.
    public private(set) var isReconnecting = false

    /// 0.5 to 3, 1 is normal. Kept across books and launches.
    public var rate: Float {
        didSet {
            // Assigning here runs this observer again (the observation macro
            // routes it through the setter), so only when it needs clamping.
            let clamped = min(max(rate, Self.rateRange.lowerBound), Self.rateRange.upperBound)
            if clamped != rate {
                rate = clamped
                return
            }
            defaults.set(rate, forKey: Self.rateKey)
            player.rate = rate
            publishNowPlaying()
        }
    }
    public var skipBackInterval: TimeInterval {
        didSet {
            defaults.set(skipBackInterval, forKey: Self.skipBackKey)
            publishNowPlaying()
        }
    }
    public var skipForwardInterval: TimeInterval {
        didSet {
            defaults.set(skipForwardInterval, forKey: Self.skipForwardKey)
            publishNowPlaying()
        }
    }

    /// Called when a book is about to play, so music (or whatever else holds
    /// the player) can let go first.
    @ObservationIgnored public var onWillStartPlayback: (@MainActor () -> Void)?

    public var duration: TimeInterval { book?.duration ?? 0 }
    /// 0...1, 1 normal: lowered to fade out (the sleep timer).
    public var outputVolume: Float {
        get { fadeVolume }
        set {
            fadeVolume = newValue
            applyVolume()
        }
    }

    /// The listener's own level for this app, 0...1 (the Mac's volume slider),
    /// multiplied with the fade so a sleep timer's fade never undoes it.
    public var userVolume: Float = 1 {
        didSet { applyVolume() }
    }

    @ObservationIgnored private var fadeVolume: Float = 1

    private func applyVolume() {
        player.volume = fadeVolume * min(max(userVolume, 0), 1)
    }
    public var isPlaying: Bool { status == .playing || isActivating || isReconnecting }

    /// The chapter `position` is in (the last one once past its end).
    public var currentChapter: BookChapter? {
        guard let chapters = book?.chapters, !chapters.isEmpty else { return nil }
        return chapters.last { $0.start <= position } ?? chapters.first
    }

    @ObservationIgnored private let player: any AudioPlayer
    @ObservationIgnored private let audioSession: any AudioSessionControlling
    @ObservationIgnored private let nowPlaying: (any NowPlayingControlling)?
    /// Whether this engine holds the player and the lock screen right now.
    @ObservationIgnored private var isAttached = false
    @ObservationIgnored private var lastNowPlaying: NowPlayingInfo?
    @ObservationIgnored private var publishedChapterID: Int?
    @ObservationIgnored private let server: any AudiobookServing
    @ObservationIgnored private let store: BookProgressStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let clientVersion: String
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private let scheduler: any Scheduling
    @ObservationIgnored private let network: (any NetworkMonitoring)?
    @ObservationIgnored private let recoveryPolicy: RecoveryPolicy

    // Network recovery, as for music: a failed or stalled stream is retried
    // at the same place a few times, and again when the network returns.
    @ObservationIgnored private var recoveryAttempts = 0
    @ObservationIgnored private var pendingRecovery: ScheduledAction?
    @ObservationIgnored private var stallCheck: ScheduledAction?
    @ObservationIgnored private var lastRetryPosition: TimeInterval = 0
    /// The retries ran out while the listener was listening.
    @ObservationIgnored private var retryWhenNetworkReturns = false
    @ObservationIgnored private var pendingNextRebuild: ScheduledAction?
    @ObservationIgnored private var nextRebuildAttempts = 0

    /// Which file each loaded player item plays (index into `book.tracks`).
    @ObservationIgnored private var trackOfEntry: [QueueEntry.ID: Int] = [:]
    @ObservationIgnored private var currentTrack = 0
    /// The last file handed to the player; the one after it is loaded when
    /// the current one starts, so the hand-over has no gap.
    @ObservationIgnored private var lastQueuedTrack = 0
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var authorization = ""

    @ObservationIgnored private var activationRequest = 0
    @ObservationIgnored private var isActivating = false
    @ObservationIgnored private var activationTask: Task<Void, Never>?
    @ObservationIgnored private var resumeAfterInterruption = false
    /// Cars often send "play" by themselves as they connect: ignored for a
    /// moment after one does, unless Settings > CarPlay > Play When CarPlay
    /// Connects is on (the same rule as music's).
    @ObservationIgnored private var connectionGuard = ConnectionPlayGuard()
    @ObservationIgnored public var playsWhenDeviceConnects: @MainActor () -> Bool = { false }

    @ObservationIgnored private var serverSession: PlaySession?
    /// Real seconds listened since the last report that got through.
    @ObservationIgnored private var unsentListened: TimeInterval = 0
    @ObservationIgnored private var listenedSinceSyncAttempt: TimeInterval = 0
    @ObservationIgnored private var listeningStartedAt: Date?
    @ObservationIgnored private var listeningStartPosition: TimeInterval = 0
    @ObservationIgnored private var lastSavedPosition: TimeInterval = 0
    /// Server calls run one after another, so a close never overtakes a sync.
    @ObservationIgnored private var serverQueue: Task<Void, Never>?

    /// What Settings and the player offer. A saved value outside these still
    /// works (see `choices(_:including:)`).
    public static let skipBackChoices: [TimeInterval] = [10, 15, 30, 45, 60]
    public static let skipForwardChoices: [TimeInterval] = [10, 15, 30, 45, 60, 90]
    public static let speedChoices: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    /// `choices`, with `current` among them (in order) if it isn't already, so a
    /// picker never has a selection it can't show.
    public static func choices<Value: Comparable>(_ choices: [Value], including current: Value) -> [Value] {
        choices.contains(current) ? choices : (choices + [current]).sorted()
    }

    static let rateRange: ClosedRange<Float> = 0.5...3
    static let saveInterval: TimeInterval = 10
    static let syncInterval: TimeInterval = 20
    static let rateKey = "bookPlaybackRate"
    static let skipBackKey = "bookSkipBack"
    static let skipForwardKey = "bookSkipForward"
    private static let logger = Logger(subsystem: "MusicApp", category: "AudiobookEngine")

    public init(
        player: any AudioPlayer,
        audioSession: any AudioSessionControlling,
        server: any AudiobookServing,
        store: BookProgressStore,
        nowPlaying: (any NowPlayingControlling)? = nil,
        defaults: UserDefaults = .standard,
        clientVersion: String,
        now: @escaping @MainActor () -> Date = { Date() },
        scheduler: any Scheduling = TaskScheduler(),
        network: (any NetworkMonitoring)? = nil,
        recoveryPolicy: RecoveryPolicy = RecoveryPolicy()
    ) {
        self.player = player
        self.audioSession = audioSession
        self.nowPlaying = nowPlaying
        self.server = server
        self.store = store
        self.defaults = defaults
        self.clientVersion = clientVersion
        self.now = now
        self.scheduler = scheduler
        self.network = network
        self.recoveryPolicy = recoveryPolicy
        let savedRate = defaults.object(forKey: Self.rateKey) as? Float ?? 1
        rate = min(max(savedRate, Self.rateRange.lowerBound), Self.rateRange.upperBound)
        skipBackInterval = defaults.object(forKey: Self.skipBackKey) as? Double ?? 15
        skipForwardInterval = defaults.object(forKey: Self.skipForwardKey) as? Double ?? 30
    }

    /// Hands the player and audio session over to this engine: called when a
    /// book becomes the thing playing (music's engine lets go of them).
    public func attach() {
        isAttached = true
        player.onEvent = { [weak self] event in self?.handle(event) }
        audioSession.onEvent = { [weak self] event in self?.handle(event) }
        nowPlaying?.onCommand = { [weak self] command in self?.handle(command) }
        network?.onNetworkAvailable = { [weak self] in self?.networkBecameAvailable() }
        player.rate = rate
        lastNowPlaying = nil
        publishNowPlaying()
    }

    /// Lets go of the player for music: pauses (reporting the listening) and
    /// loads the player afresh the next time the book plays. The book stays open.
    public func yieldPlayback() {
        pause()
        retryWhenNetworkReturns = false
        isLoaded = false
        resumeAfterInterruption = false
        isAttached = false
    }

    // MARK: - Opening a book

    /// Makes `book` the current one, paused where the listener left off. The
    /// book before it, if any, is let go (its listening is reported).
    public func open(_ book: Book) {
        if self.book?.id == book.id { return }
        letGoOfCurrentBook()
        self.book = book
        position = min(store.startPosition(for: book.id, server: book.progress), book.duration)
        lastSavedPosition = position
        failure = nil
        status = .paused
        isLoaded = false
        flushPendingSessions()
        publishNowPlaying()
    }

    /// Stops and forgets the current book.
    public func stop() {
        letGoOfCurrentBook()
        book = nil
        position = 0
        status = .paused
        publishNowPlaying()
    }

    private func letGoOfCurrentBook() {
        guard let book else { return }
        cancelRecovery()
        retryWhenNetworkReturns = false
        cancelActivation()
        status = .paused
        if isLoaded {
            player.pause()
            player.setItems([], startPosition: 0)
        }
        saveLocal(force: true)
        reportToServer(closing: true)
        isLoaded = false
        trackOfEntry = [:]
        resumeAfterInterruption = false
        Self.logger.notice("Let go of a book at \(Int(self.position)) of \(Int(book.duration)) seconds")
    }

    /// Where `book` would start now: the newer of this device's place and the server's.
    public func resumePosition(of book: Book) -> TimeInterval {
        min(store.startPosition(for: book.id, server: book.progress), book.duration)
    }

    /// Opens `book` and plays it, from `time` if given, else where it was left.
    public func play(_ book: Book, from time: TimeInterval? = nil) {
        open(book)
        if let time { seek(to: time) }
        play()
    }

    // MARK: - Commands

    public func play() {
        guard let book, !book.tracks.isEmpty else { return }
        onWillStartPlayback?()
        // A finished book starts over.
        if position >= book.duration - 0.5 {
            position = 0
            isLoaded = false
        }
        failure = nil
        cancelRecovery()
        activationRequest += 1
        let request = activationRequest
        isActivating = true
        status = .buffering
        publishNowPlaying()
        activationTask = Task { [weak self] in
            guard let self else { return }
            let header = await server.streamAuthorizationHeader()
            guard request == activationRequest else { return }
            authorization = header
            audioSession.activate { [weak self] error in
                guard let self, request == self.activationRequest else { return }
                self.isActivating = false
                if let error {
                    self.fail(error.message)
                    return
                }
                if !self.isLoaded { self.load(at: self.position) }
                self.player.rate = self.rate
                self.player.play()
                self.beginListening()
                self.publishNowPlaying()
            }
        }
    }

    public func pause() {
        cancelActivation()
        cancelRecovery()
        retryWhenNetworkReturns = false
        // Status first: the player's own "paused" report must find us paused
        // already, or the listening is reported twice.
        let wasPlaying = status == .playing
        status = .paused
        player.pause()
        if wasPlaying || serverSession != nil { endListening() }
        publishNowPlaying()
    }

    public func togglePlayPause() {
        if status == .playing || isActivating || isReconnecting { pause() } else { play() }
    }

    /// Moves to `time` seconds from the start of the book.
    public func seek(to time: TimeInterval) {
        guard let book else { return }
        let target = min(max(time, 0), book.duration)
        position = target
        if isLoaded {
            let index = trackIndex(containing: target)
            if index == currentTrack {
                player.seek(to: target - book.tracks[index].startOffset)
            } else {
                let wasActive = status == .playing || status == .buffering
                cancelRecovery()
                load(at: target)
                if wasActive { player.play() }
            }
        }
        saveLocal(force: true)
        publishNowPlaying()
    }

    public func skip(by seconds: TimeInterval) {
        seek(to: position + seconds)
    }

    public func skipBack() { skip(by: -skipBackInterval) }
    public func skipForward() { skip(by: skipForwardInterval) }

    public func nextChapter() {
        guard let next = book?.chapters.first(where: { $0.start > position + 0.5 }) else { return }
        seek(to: next.start)
    }

    /// Back to the start of this chapter, or of the one before if it just began.
    public func previousChapter() {
        guard let chapters = book?.chapters, let current = currentChapter else { seek(to: 0); return }
        if position - current.start > 3 {
            seek(to: current.start)
        } else if let index = chapters.firstIndex(of: current), index > 0 {
            seek(to: chapters[index - 1].start)
        } else {
            seek(to: 0)
        }
    }

    // MARK: - Loading

    private func trackIndex(containing time: TimeInterval) -> Int {
        guard let tracks = book?.tracks else { return 0 }
        return tracks.lastIndex { $0.startOffset <= time } ?? 0
    }

    /// Loads the file `time` is in, and the next one for a gapless hand-over.
    private func load(at time: TimeInterval) {
        guard let book else { return }
        let index = trackIndex(containing: time)
        trackOfEntry = [:]
        var items: [PlayerItem] = []
        for candidate in [index, index + 1] where candidate < book.tracks.count {
            if let item = makeItem(for: candidate) { items.append(item) }
        }
        guard !items.isEmpty else {
            fail("This book has no audio files the server can serve.")
            return
        }
        currentTrack = index
        lastQueuedTrack = index + (items.count - 1)
        player.setItems(items, startPosition: max(time - book.tracks[index].startOffset, 0))
        player.rate = rate
        isLoaded = true
    }

    /// Where a downloaded book's file is on the device, if it is: played from
    /// there, with no network and no login.
    @ObservationIgnored public var localFile: (@MainActor (_ itemID: String, _ track: AudioTrack) -> URL?)?

    private func makeItem(for trackIndex: Int) -> PlayerItem? {
        guard let book, book.tracks.indices.contains(trackIndex) else { return nil }
        let track = book.tracks[trackIndex]
        let entry = QueueEntry.ID()
        if let file = localFile?(book.id, track) {
            trackOfEntry[entry] = trackIndex
            return PlayerItem(entryID: entry, url: file)
        }
        guard let url = server.streamURL(for: track) else { return nil }
        trackOfEntry[entry] = trackIndex
        return PlayerItem(entryID: entry, url: url, headers: ["Authorization": authorization])
    }

    private func fail(_ message: String) {
        Self.logger.error("Couldn't play: \(message, privacy: .public)")
        cancelRecovery()
        cancelActivation()
        status = .paused
        player.pause()
        failure = message
        endListening()
        publishNowPlaying()
    }

    private func cancelActivation() {
        activationRequest += 1
        isActivating = false
    }

    // MARK: - Player events

    private func handle(_ event: PlayerEvent) {
        switch event {
        case .currentItemChanged(let entry):
            guard let entry, let index = trackOfEntry[entry], let book else { return }
            // A new file: its own recovery budget.
            cancelRecovery()
            nextRebuildAttempts = 0
            currentTrack = index
            position = max(position, book.tracks[index].startOffset)
            if index == lastQueuedTrack, index + 1 < book.tracks.count, let next = makeItem(for: index + 1) {
                player.append(next)
                lastQueuedTrack = index + 1
            }
        case .timeChanged(let seconds):
            guard let book, isLoaded, book.tracks.indices.contains(currentTrack) else { return }
            let newPosition = book.tracks[currentTrack].startOffset + seconds
            let moved = newPosition - position
            // Only steady playback counts as listening, not a jump.
            if status == .playing, moved > 0, moved < 5 {
                let real = moved / Double(rate)
                unsentListened += real
                listenedSinceSyncAttempt += real
            }
            position = newPosition
            if recoveryAttempts > 0, position - lastRetryPosition >= recoveryPolicy.playbackNeededToReset {
                recoveryAttempts = 0
            }
            if abs(position - lastSavedPosition) >= Self.saveInterval { saveLocal(force: true) }
            if listenedSinceSyncAttempt >= Self.syncInterval { reportToServer(closing: false) }
            if currentChapter?.id != publishedChapterID { publishNowPlaying() }
        case .statusChanged(let newStatus):
            // The player reports "paused" while the audio session is being claimed.
            if isActivating && newStatus == .paused { return }
            // Until the retry runs, the dropped stream's reports are stale.
            if isReconnecting { return }
            if newStatus != .playing, status == .playing { endListening() }
            status = newStatus
            if newStatus == .playing { beginListening() }
            publishNowPlaying()
        case .reachedEnd:
            finishBook()
        case .itemFailed(let entry, let message):
            guard let index = trackOfEntry[entry] else { return }
            if index == currentTrack {
                Self.logger.error("Current file failed: \(message, privacy: .public)")
                currentFileFailed(message)
            } else if index == lastQueuedTrack {
                Self.logger.error("Next file failed: \(message, privacy: .public)")
                scheduleNextRebuild(trackIndex: index)
            }
        case .stalled(let entry):
            guard trackOfEntry[entry] == currentTrack else { return }
            scheduleStallCheck()
        case .durationKnown, .streamTitle:
            break
        }
    }

    // MARK: - Recovery

    private var isListening: Bool { status != .paused || isActivating }

    private func currentFileFailed(_ message: String) {
        stallCheck?.cancel()
        stallCheck = nil
        isLoaded = false
        guard isListening else {
            // Nobody is listening: show it, and play tries again.
            fail(message)
            return
        }
        guard recoveryAttempts < recoveryPolicy.retryDelays.count else {
            Self.logger.error("Giving up after \(self.recoveryAttempts) retries")
            fail(message)
            retryWhenNetworkReturns = true
            return
        }
        isReconnecting = true
        status = .buffering
        let delay = recoveryPolicy.retryDelays[recoveryAttempts]
        recoveryAttempts += 1
        pendingRecovery?.cancel()
        pendingRecovery = scheduler.schedule(after: delay) { [weak self] in self?.retryCurrentFile() }
        publishNowPlaying()
    }

    /// Loads the file again at the last known place.
    private func retryCurrentFile() {
        pendingRecovery = nil
        isReconnecting = false
        lastRetryPosition = position
        load(at: position)
        guard isLoaded else { return }
        player.play()
        publishNowPlaying()
    }

    /// A stalled player usually recovers by itself; reload only if it doesn't.
    private func scheduleStallCheck() {
        guard isListening, stallCheck == nil else { return }
        stallCheck = scheduler.schedule(after: recoveryPolicy.stallGracePeriod) { [weak self] in
            guard let self else { return }
            stallCheck = nil
            guard status != .playing, isListening else { return }
            currentFileFailed("Playback stalled")
        }
    }

    private func scheduleNextRebuild(trackIndex: Int) {
        guard pendingNextRebuild == nil, nextRebuildAttempts < recoveryPolicy.retryDelays.count else { return }
        let delay = recoveryPolicy.retryDelays[nextRebuildAttempts]
        nextRebuildAttempts += 1
        pendingNextRebuild = scheduler.schedule(after: delay) { [weak self] in
            guard let self else { return }
            pendingNextRebuild = nil
            // Only if that file is still the next one and the player still has the book.
            guard isLoaded, lastQueuedTrack == trackIndex, currentTrack == trackIndex - 1,
                  let item = makeItem(for: trackIndex) else { return }
            player.replaceUpcoming(with: item)
        }
    }

    private func networkBecameAvailable() {
        if isReconnecting {
            pendingRecovery?.cancel()
            retryCurrentFile()
        } else if retryWhenNetworkReturns, failure != nil {
            retryWhenNetworkReturns = false
            recoveryAttempts = 0
            play()
        }
    }

    private func cancelRecovery() {
        pendingRecovery?.cancel()
        pendingRecovery = nil
        stallCheck?.cancel()
        stallCheck = nil
        pendingNextRebuild?.cancel()
        pendingNextRebuild = nil
        isReconnecting = false
    }

    private func finishBook() {
        guard let book else { return }
        position = book.duration
        status = .paused
        isLoaded = false
        store.save(LocalBookPosition(itemID: book.id, position: book.duration, duration: book.duration, updatedAt: now(), isFinished: true))
        lastSavedPosition = position
        reportToServer(closing: true)
        publishNowPlaying()
    }

    // MARK: - Lock screen, Control Center, headphones and CarPlay

    /// The CarPlay screen just connected; its own play command may follow.
    public func carPlayConnected() {
        connectionGuard.deviceConnected(at: now())
    }

    private func handle(_ command: RemoteCommand) {
        let startsPlayback = command == .play || (command == .togglePlayPause && status != .playing && !isActivating)
        if startsPlayback, connectionGuard.blocksPlay(at: now()), !playsWhenDeviceConnects() { return }
        switch command {
        case .play: play()
        case .pause: pause()
        case .togglePlayPause: togglePlayPause()
        case .seek(let time): seek(to: time)
        case .skip(let seconds): skip(by: seconds)
        case .setRate(let newRate): rate = newRate
        // Track buttons (headphone clicks, CarPlay) move between chapters.
        case .next: nextChapter()
        case .previous: previousChapter()
        case .setShuffle, .setRepeat: break
        }
    }

    /// What the lock screen shows: the chapter as the title, the whole book as
    /// the timeline. The cover is named "book:<item id>" for the app to load.
    private func publishNowPlaying() {
        guard isAttached, let nowPlaying else { return }
        guard let book else {
            if lastNowPlaying != nil { nowPlaying.update(nil) }
            lastNowPlaying = nil
            publishedChapterID = nil
            return
        }
        let chapter = currentChapter
        publishedChapterID = chapter?.id
        let chapterTitle = chapter?.title ?? ""
        let info = NowPlayingInfo(
            title: chapterTitle.isEmpty ? book.title : chapterTitle,
            artist: book.authors.isEmpty ? nil : book.authors.joined(separator: ", "),
            album: book.title,
            coverArtID: book.hasCover ? "book:\(book.id)" : nil,
            duration: book.duration,
            elapsed: position,
            isPlaying: status == .playing,
            hasNext: book.chapters.contains { $0.start > position + 0.5 },
            hasPrevious: true,
            rate: rate,
            skipBackInterval: skipBackInterval,
            skipForwardInterval: skipForwardInterval
        )
        guard info != lastNowPlaying else { return }
        lastNowPlaying = info
        nowPlaying.update(info)
    }

    // MARK: - Interruptions and route changes

    private func handle(_ event: AudioSessionEvent) {
        switch event {
        case .interruptionBegan:
            guard status == .playing || isActivating else { return }
            resumeAfterInterruption = true
            pause()
        case .interruptionEnded(let shouldResume):
            let resume = resumeAfterInterruption && shouldResume
            resumeAfterInterruption = false
            if resume { play() }
        case .outputDeviceLost:
            // Never fall back to the speaker on our own.
            guard status == .playing || isActivating else { return }
            resumeAfterInterruption = false
            pause()
        case .autoplayDeviceConnected:
            connectionGuard.deviceConnected(at: now())
        case .mediaServicesLost:
            guard status == .playing || isActivating else { return }
            resumeAfterInterruption = true
            pause()
        case .mediaServicesReset:
            let wasPlaying = resumeAfterInterruption
            resumeAfterInterruption = false
            player.rebuild()
            player.rate = rate
            isLoaded = false
            if wasPlaying { play() }
        }
    }

    // MARK: - Saving and reporting

    private func saveLocal(force: Bool) {
        guard let book, force else { return }
        lastSavedPosition = position
        store.save(LocalBookPosition(itemID: book.id, position: position, duration: book.duration, updatedAt: now()))
    }

    private func beginListening() {
        if listeningStartedAt == nil {
            listeningStartedAt = now()
            listeningStartPosition = position
        }
        openServerSessionIfNeeded()
    }

    /// Playback stopped for now: keep the place and tell the server.
    private func endListening() {
        saveLocal(force: true)
        reportToServer(closing: false)
    }

    private func openServerSessionIfNeeded() {
        guard serverSession == nil, let book else { return }
        enqueueServerWork { [self] in
            guard serverSession == nil else { return }
            serverSession = try? await server.startPlaying(book.id, clientVersion: clientVersion)
        }
    }

    /// Tells the server where the listener is and how long they've listened.
    /// `closing` ends the session. If the server can't be reached, the listening
    /// is kept: sent with the next report, or as an offline session at the end.
    private func reportToServer(closing: Bool) {
        guard let book else { return }
        let reportedPosition = position
        let listened = unsentListened
        listenedSinceSyncAttempt = 0
        let startedAt = listeningStartedAt ?? now()
        let startPosition = listeningStartPosition
        if closing { listeningStartedAt = nil }
        // Nothing listened and no session open: nothing to tell the server.
        guard listened > 0 || serverSession != nil else { return }
        unsentListened = 0
        enqueueServerWork { [self] in
            if serverSession == nil {
                serverSession = try? await server.startPlaying(book.id, clientVersion: clientVersion)
            }
            if let session = serverSession {
                do {
                    if closing {
                        try await server.close(session: session.id, currentTime: reportedPosition, timeListened: listened, duration: book.duration)
                        serverSession = nil
                    } else {
                        try await server.sync(session: session.id, currentTime: reportedPosition, timeListened: listened, duration: book.duration)
                    }
                    return
                } catch AudiobookshelfError.notFound {
                    // The server dropped the session; a new one opens with the next report.
                    serverSession = nil
                } catch {
                    Self.logger.notice("Couldn't report progress; keeping it for later")
                }
            }
            unsentListened += listened
            guard closing, unsentListened > 0 else { return }
            store.addPending(OfflineListeningSession(
                itemID: book.id, title: book.title, author: book.authors.first, duration: book.duration,
                startTime: startPosition, currentTime: reportedPosition, timeListened: unsentListened,
                startedAt: startedAt, endedAt: now()
            ))
            unsentListened = 0
        }
    }

    /// Sends listening done without the server.
    private func flushPendingSessions() {
        let pending = store.pendingSessions
        guard !pending.isEmpty else { return }
        enqueueServerWork { [self] in
            for session in pending {
                do {
                    try await server.uploadOfflineSession(session, clientVersion: clientVersion)
                    store.removePending(id: session.id)
                } catch {
                    return
                }
            }
        }
    }

    private func enqueueServerWork(_ work: @escaping @MainActor () async -> Void) {
        let previous = serverQueue
        serverQueue = Task { @MainActor in
            await previous?.value
            await work()
        }
    }

    /// Waits for a play request's start-up and the server calls started so
    /// far. For tests.
    func settle() async {
        await activationTask?.value
        await serverQueue?.value
        await serverQueue?.value
    }
}
