import NavidromeCore
import SwiftUI

/// What the player screen's right side shows.
enum PlayerTab { case lyrics, queue }

/// The player screen, laid over the whole window as in Music: the cover and
/// controls on the left, the lyrics or the queue on the right, the cover's
/// colors behind. Clicking the playing song, Lyrics or Up Next opens it.
struct MacPlayerScreen: View {
    let model: AppModel
    let library: Library
    @Binding var tab: PlayerTab?

    private var engine: PlaybackEngine { library.engine }
    private var shown: PlayerTab { tab ?? .lyrics }

    var body: some View {
        ZStack {
            background
            if let song = engine.queue.current?.song {
                HStack(spacing: 40) {
                    controls(song)
                        .frame(maxWidth: 440)
                        .frame(maxWidth: .infinity)
                    Group {
                        switch shown {
                        case .lyrics: MacLyricsScene(library: library, song: song)
                        case .queue: MacQueueScene(library: library)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 48)
                .padding(.top, 70)
                .padding(.bottom, 56)
            } else {
                ContentUnavailableView("Nothing Playing", systemImage: "music.note")
            }
            chrome
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onExitCommand { tab = nil }
    }

    // MARK: Background

    /// The cover, enlarged and blurred, under a dark wash.
    private var background: some View {
        // The cover is an overlay, so its size never makes the window's content taller.
        Color.black.overlay {
            ZStack {
                MacCover(library: library, coverArtID: engine.currentCoverArtID, corner: 0)
                    .frame(width: 900, height: 900)
                    .blur(radius: 120)
                    .saturation(1.3)
                    .opacity(0.8)
                Color.black.opacity(0.35)
            }
        }
        .clipped()
        .ignoresSafeArea()
    }

    // MARK: Window controls

    private var chrome: some View {
        VStack {
            HStack {
                Button("Close", systemImage: "xmark") { tab = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.15), in: .circle)
                    .contentShape(.circle)
                    .padding(.leading, 84)
                    .help("Close")
                Spacer()
                MacAirPlayPicker().frame(width: 28, height: 28)
            }
            // In line with the window's traffic lights, as in other Mac apps.
            .padding(.top, 8).padding(.trailing, 16)
            Spacer()
            HStack {
                Spacer()
                HStack(spacing: 4) {
                    tabButton("Lyrics", "quote.bubble", .lyrics)
                    tabButton("Up Next", "list.bullet", .queue)
                }
                .padding(4)
                .background(.white.opacity(0.12), in: .capsule)
            }
            .padding([.bottom, .trailing], 16)
        }
    }

    private func tabButton(_ title: String, _ symbol: String, _ value: PlayerTab) -> some View {
        Button(title, systemImage: symbol) { tab = value }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .frame(width: 34, height: 26)
            .background(shown == value ? AnyShapeStyle(.white.opacity(0.28)) : AnyShapeStyle(.clear), in: .capsule)
            .help(title)
    }

    // MARK: Left side

    private func controls(_ song: Song) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 0)
            MacCover(library: library, coverArtID: engine.currentCoverArtID, corner: 10, placeholder: song.isLive ? "dot.radiowaves.left.and.right" : "music.note")
                // Square, and smaller in a short window so the controls stay on screen.
                .aspectRatio(1, contentMode: .fit)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 10)
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    // A station shows the song it announces, with its own name beneath.
                    Text(engine.currentTitle ?? song.title).font(.title3.weight(.semibold)).lineLimit(2)
                    Text(song.isLive ? (engine.currentSubtitle ?? "") : [song.artist, song.album].compactMap { $0 }.joined(separator: " — "))
                        .foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                Spacer()
                if !song.isLive { heart(song) }
                MacMoreMenu(model: model, library: library, song: song)
            }
            MacScrubber(engine: engine)
            transport
            MacVolumeSlider(model: model, ink: .white.opacity(0.7)).frame(maxWidth: .infinity)
            if song.isLive { MacLiveRadioTools(library: library, song: song) }
            Spacer(minLength: 0)
        }
    }

    private func heart(_ song: Song) -> some View {
        let isFavorite = library.stars.isStarred(.song(id: song.id), fromServer: song.isStarred)
        return Button(isFavorite ? "Unfavorite" : "Favorite", systemImage: isFavorite ? "heart.fill" : "heart") {
            Task { await library.stars.toggle(.song(id: song.id), fromServer: song.isStarred) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(isFavorite ? AnyShapeStyle(.red) : AnyShapeStyle(.white.opacity(0.8)))
        .frame(width: 30, height: 30)
        .background(.white.opacity(0.15), in: .circle)
        .help(isFavorite ? "Remove from Favorites" : "Add to Favorites")
    }

    private var transport: some View {
        HStack {
            Button("Shuffle", systemImage: "shuffle") { engine.toggleShuffle() }
                .opacity(engine.isShuffled ? 1 : 0.5)
            Spacer()
            Button("Previous", systemImage: "backward.fill") { engine.previous() }
                .font(.title)
            Spacer()
            Button(engine.status.isActive ? "Pause" : "Play", systemImage: engine.status.isActive ? "pause.fill" : "play.fill") {
                engine.togglePlayPause()
            }
            .font(.system(size: 40))
            Spacer()
            Button("Next", systemImage: "forward.fill") { engine.next() }
                .font(.title)
                .disabled(!engine.canGoNext)
            Spacer()
            Button("Repeat", systemImage: engine.repeatMode == .one ? "repeat.1" : "repeat") { engine.cycleRepeatMode() }
                .opacity(engine.repeatMode == .off ? 0.5 : 1)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.title3)
        .padding(.horizontal, 8)
    }
}

/// A position slider with elapsed and remaining time.
struct MacScrubber: View {
    let engine: PlaybackEngine
    @State private var scrubPosition: Double?

    var body: some View {
        if let duration = engine.duration, duration > 0, !engine.isLive {
            VStack(spacing: 2) {
                Slider(value: Binding(get: { scrubPosition ?? min(engine.position, duration) }, set: { scrubPosition = $0 }), in: 0...duration) { editing in
                    if !editing, let target = scrubPosition {
                        engine.seek(to: target)
                        scrubPosition = nil
                    }
                }
                .controlSize(.mini)
                .accessibilityLabel("Position")
                HStack {
                    Text(time(scrubPosition ?? engine.position))
                    Spacer()
                    Text("-" + time(max(duration - (scrubPosition ?? engine.position), 0)))
                }
                .font(.caption2).monospacedDigit().foregroundStyle(.white.opacity(0.6))
            }
        } else {
            Text("Live").font(.caption).foregroundStyle(.white.opacity(0.6)).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}

/// The lyrics, the current line large and the others blurrier the further they are.
struct MacLyricsScene: View {
    let library: Library
    let song: Song
    @State private var isShowingNoMore = false
    @State private var clock = LyricsClock()
    private var engine: PlaybackEngine { library.engine }

    var body: some View {
        Group {
            switch library.lyrics.state {
            case .loaded(let lyrics): lines(lyrics)
            case .loading, .idle: ProgressView()
            case .instrumental: message("Instrumental", "music.quarternote.3")
            case .radio: message("Radio streams have no lyrics.", "dot.radiowaves.left.and.right")
            case .none(let note): message(note ?? "No lyrics found.", "text.quote")
            case .failed(let text): message(text, "exclamationmark.triangle")
            }
        }
        .overlay(alignment: .bottomLeading) {
            if case .loaded(let lyrics) = library.lyrics.state {
                HStack {
                    if library.settings.settings.findLyricsOnline {
                        Button(library.lyrics.isTryingAnother ? "Looking…" : "Wrong Lyrics?") {
                            Task { if await library.lyrics.tryAnother() == .noMore { isShowingNoMore = true } }
                        }
                        .disabled(library.lyrics.isTryingAnother)
                        .buttonStyle(.plain)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.white.opacity(0.15), in: .capsule)
                    }
                    if lyrics.isSynced { timingMenu }
                }
            }
        }
        .alert("No Other Lyrics", isPresented: $isShowingNoMore) {
            Button("OK") {}
        } message: {
            Text("LRCLIB has no other match for this song.")
        }
        .task(id: song.id) {
            await library.lyrics.load(song, onlineAllowed: library.settings.settings.findLyricsOnline)
        }
    }

    private func message(_ text: String, _ symbol: String) -> some View {
        ContentUnavailableView(text, systemImage: symbol)
    }

    /// Seconds earlier to show this song's lyrics (negative: later).
    private var offset: TimeInterval { library.lyricsTiming.offset(for: song.id) }

    private func lines(_ lyrics: Lyrics) -> some View {
        // The current line is worked out ten times a second; only that line
        // redraws every frame, to light its words as they're sung.
        TimelineView(.periodic(from: .now, by: 0.1)) { timeline in
            let time = clock.time(engine: engine, at: timeline.date) + offset
            let current = lyrics.isSynced ? lyrics.lineIndex(at: time) : nil
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 26) {
                        ForEach(lyrics.lines) { line in
                            MacLyricLine(line: line, current: current, isSynced: lyrics.isSynced, clock: clock, engine: engine, offset: offset)
                                .id(line.id)
                                .contentShape(.rect)
                                .onTapGesture { if let start = line.start { engine.seek(to: max(start - offset, 0)) } }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 200)
                }
                .onChange(of: current, initial: true) { _, line in
                    guard let line else { return }
                    withAnimation(.easeInOut(duration: 0.5)) { proxy.scrollTo(line, anchor: .center) }
                }
            }
        }
    }

    /// Nudges the lyrics earlier or later when they run behind or ahead of
    /// the singing; remembered for the song.
    private var timingMenu: some View {
        let timing = library.lyricsTiming
        let current = timing.offset(for: song.id)
        return Menu {
            Section("Lyrics out of step with the singing?") {
                Button("Show Earlier (\u{2212}\(LyricsTiming.step.formatted()) s)", systemImage: "backward") { timing.earlier(song.id) }
                Button("Show Later (+\(LyricsTiming.step.formatted()) s)", systemImage: "forward") { timing.later(song.id) }
            }
            if current != 0 {
                Button("Reset Timing", systemImage: "arrow.counterclockwise") { timing.reset(song.id) }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                if let shift = LyricsTiming.describe(current) { Text(shift).font(.footnote.weight(.semibold)) }
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.white.opacity(0.15), in: .capsule)
        .help("Lyrics timing")
    }
}

/// One line of lyrics. The current one is bright and redraws every frame to
/// light each word as it's sung, letter by letter; the rest are dim and softer
/// the further they are. Unsynced lyrics are all plain.
private struct MacLyricLine: View {
    let line: Lyrics.Line
    let current: Int?
    let isSynced: Bool
    let clock: LyricsClock
    let engine: PlaybackEngine
    let offset: TimeInterval

    private var isCurrent: Bool { line.id == current }
    private var distance: Int { abs(line.id - (current ?? line.id)) }

    var body: some View {
        Group {
            if line.isBreak {
                Color.clear.frame(height: 6)
            } else if !isSynced {
                Text(line.text).foregroundStyle(.white)
            } else if isCurrent {
                TimelineView(.animation) { timeline in
                    Text(Self.lit(line, at: clock.time(engine: engine, at: timeline.date) + offset))
                }
            } else {
                Text(line.text).foregroundStyle(.white.opacity(0.35))
            }
        }
        .font(.system(size: 34, weight: .bold))
        .frame(maxWidth: .infinity, alignment: .leading)
        .blur(radius: isCurrent || !isSynced ? 0 : min(Double(distance), 4) * 0.8)
        .animation(.easeOut(duration: 0.35), value: isCurrent)
    }

    /// The line with each letter as bright as how far the singing has got
    /// through its word.
    static func lit(_ line: Lyrics.Line, at time: TimeInterval) -> AttributedString {
        guard !line.words.isEmpty else {
            var whole = AttributedString(line.text)
            whole.foregroundColor = .white
            return whole
        }
        var result = AttributedString()
        for (index, word) in line.words.enumerated() {
            let progress = Lyrics.progress(of: word, at: time)
            let letters = Array(word.text)
            for (position, letter) in letters.enumerated() {
                let lit = min(max(progress * Double(letters.count) - Double(position), 0), 1)
                var piece = AttributedString(String(letter))
                piece.foregroundColor = .white.opacity(0.6 + 0.4 * lit)
                result += piece
            }
            if index < line.words.count - 1 { result += AttributedString(" ") }
        }
        return result
    }
}

/// The queue: Continue Playing, with Clear. Double-click a song to jump to it.
struct MacQueueScene: View {
    let library: Library
    private var engine: PlaybackEngine { library.engine }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading) {
                    Text("Continue Playing").font(.title3.bold())
                    if let name = engine.queue.current?.song.album {
                        Text("From \(name)").foregroundStyle(.white.opacity(0.6))
                    }
                }
                Spacer()
                Button("Clear") { engine.clearUpNext() }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                    .disabled(engine.queue.upNext.isEmpty)
            }
            Divider().overlay(.white.opacity(0.2))
            if engine.queue.upNext.isEmpty {
                ContentUnavailableView("Nothing Up Next", systemImage: "list.bullet")
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(engine.queue.upNext) { entry in row(entry) }
                    }
                }
            }
        }
    }

    private func row(_ entry: QueueEntry) -> some View {
        HStack(spacing: 12) {
            MacCover(library: library, coverArtID: entry.song.coverArtID, corner: 4)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.song.title).lineLimit(1)
                Text([entry.song.artist, entry.song.album].compactMap { $0 }.joined(separator: " — "))
                    .font(.callout).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            Spacer()
        }
        .padding(.vertical, 6)
        .contentShape(.rect)
        .onTapGesture(count: 2) { engine.jump(to: entry.id) }
        .contextMenu {
            MacSongMenu(library: library, songs: [entry.song])
            Divider()
            Button("Remove from Queue", systemImage: "minus.circle") { engine.removeFromQueue(entry.id) }
        }
    }
}

/// The song's "…" menu: everything in the right-click menu, plus rating,
/// sleep timer, equalizer and visualizer. Used by the bar and the player screen.
struct MacMoreMenu: View {
    let model: AppModel
    let library: Library
    let song: Song
    @State private var isEqualizerShown = false
    @State private var isVisualizerShown = false

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            if song.isLive {
                // A station isn't a song on the server: it has Station Info instead.
                Button("Song Info", systemImage: "music.note") { library.openOnAirSongInfo() }
                    .disabled(library.onAir.onAir == nil)
                Button("Station Info", systemImage: "antenna.radiowaves.left.and.right") {
                    if let subject = StationInfoSubject.playing(
                        song, saved: [], tuned: library.spinTheDial.tuned?.station, announced: library.engine.streamTitle
                    ) {
                        library.info.open(.station(subject, playing: song.liveStreamURL))
                    }
                }
            } else {
                MacSongMenu(library: library, songs: [song])
            }
            Divider()
            Menu("Sleep Timer", systemImage: "moon.zzz") {
                if library.sleepTimer.mode != nil {
                    Button("Turn Off Timer") { library.sleepTimer.cancel() }
                    Divider()
                }
                ForEach(SleepTimer.minuteChoices, id: \.self) { minutes in
                    Button(minutes == 60 ? "1 Hour" : "\(minutes) Minutes") { library.sleepTimer.start(minutes: minutes) }
                }
                if !song.isLive { Button("End of Song") { library.sleepTimer.startEndOfSong() } }
            }
            if !song.isLive {
                Button("Equalizer…", systemImage: "slider.vertical.3") { isEqualizerShown = true }
            }
            Button("Visualizer", systemImage: "waveform") { isVisualizerShown = true }
        }
        .labelStyle(.iconOnly)
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .popover(isPresented: $isEqualizerShown, arrowEdge: .top) { MacEqualizerPanel(equalizer: model.equalizer) }
        .sheet(isPresented: $isVisualizerShown) {
            VisualizerView(model: model, engine: library.engine).frame(minWidth: 800, minHeight: 560)
        }
        #if DEBUG
        // A screenshot of the visualizer (see scripts/mac-screenshots.sh).
        .task { if ScreenshotScript.screen == .visualizer { isVisualizerShown = true } }
        #endif
        .help("More")
    }
}
