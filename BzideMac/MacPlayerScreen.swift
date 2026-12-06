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
        ZStack {
            Color.black
            MacCover(library: library, coverArtID: engine.currentCoverArtID, corner: 0)
                .frame(width: 900, height: 900)
                .blur(radius: 120)
                .saturation(1.3)
                .opacity(0.8)
            Color.black.opacity(0.35)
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
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.15), in: .circle)
                    .padding(.leading, 84)
                    .help("Close")
                Spacer()
                MacAirPlayPicker().frame(width: 28, height: 28)
            }
            .padding([.top, .trailing], 14)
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
            MacCover(library: library, coverArtID: song.coverArtID, corner: 10)
                .shadow(color: .black.opacity(0.5), radius: 24, y: 10)
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.title3.weight(.semibold)).lineLimit(2)
                    Text([song.artist, song.album].compactMap { $0 }.joined(separator: " — "))
                        .foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                Spacer()
                if !song.isLive { heart(song) }
                MacMoreMenu(model: model, library: library, song: song)
            }
            MacScrubber(engine: engine)
            transport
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
            if case .loaded = library.lyrics.state, library.settings.settings.findLyricsOnline {
                Button(library.lyrics.isTryingAnother ? "Looking…" : "Wrong Lyrics?") {
                    Task { if await library.lyrics.tryAnother() == .noMore { isShowingNoMore = true } }
                }
                .disabled(library.lyrics.isTryingAnother)
                .buttonStyle(.plain)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.white.opacity(0.15), in: .capsule)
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

    private func lines(_ lyrics: Lyrics) -> some View {
        let current = lyrics.isSynced ? lyrics.lineIndex(at: engine.position) : nil
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 26) {
                    ForEach(lyrics.lines) { line in
                        let distance = current.map { abs($0 - line.id) } ?? 0
                        Text(line.isBreak ? " " : line.text)
                            .font(.system(size: 34, weight: .bold))
                            .foregroundStyle(.white.opacity(distance == 0 ? 1 : 0.45))
                            .blur(radius: min(Double(distance) * 1.2, 5))
                            .id(line.id)
                            .onTapGesture { if let start = line.start { engine.seek(to: start) } }
                            .animation(.easeInOut(duration: 0.35), value: distance)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 200)
            }
            .onChange(of: current) { _, line in
                guard let line else { return }
                withAnimation(.easeInOut(duration: 0.5)) { proxy.scrollTo(line, anchor: .center) }
            }
            .onAppear {
                if let current { proxy.scrollTo(current, anchor: .center) }
            }
        }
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
            MacSongMenu(library: library, songs: [song])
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
        .help("More")
    }
}
