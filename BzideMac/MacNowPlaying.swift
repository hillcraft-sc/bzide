import NavidromeCore
import SwiftUI

/// The song playing: a large cover with its details, the favorite and rating
/// controls, and the lyrics beside it, scrolling with the song when they're timed.
struct MacNowPlaying: View {
    let model: AppModel
    let library: Library
    /// Off while the side panel already shows the lyrics, so they aren't there twice.
    var showsLyrics = true
    @State private var isEqualizerShown = false
    @State private var isVisualizerShown = false
    private var engine: PlaybackEngine { library.engine }

    var body: some View {
        Group {
            if let song = engine.queue.current?.song {
                HStack(alignment: .top, spacing: 0) {
                    details(song)
                        .frame(width: 380)
                        .padding(32)
                        .frame(maxWidth: showsLyrics ? nil : .infinity)
                    if showsLyrics {
                        Divider()
                        MacLyrics(library: library, song: song)
                    }
                }
            } else {
                ContentUnavailableView("Nothing Playing", systemImage: "music.note", description: Text("Choose something to play."))
            }
        }
        .navigationTitle("Now Playing")
        .sheet(isPresented: $isVisualizerShown) {
            VisualizerView(model: model, engine: engine)
                .frame(minWidth: 800, minHeight: 560)
        }
    }

    private func details(_ song: Song) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            MacCover(library: library, coverArtID: song.coverArtID, corner: 10)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(song.title).font(.title.bold()).lineLimit(3)
                if let artist = song.artist { Text(artist).font(.title3).foregroundStyle(.tint) }
                if let album = song.album { Text(album).foregroundStyle(.secondary) }
            }
            HStack(spacing: 18) {
                if !song.isLive {
                    favoriteButton(song)
                    ratingMenu(song)
                }
                MacSleepTimerMenu(timer: library.sleepTimer, isLive: song.isLive)
                    .font(.title2)
                if !song.isLive {
                    Button("Equalizer", systemImage: "slider.vertical.3") { isEqualizerShown.toggle() }
                        .labelStyle(.iconOnly).buttonStyle(.plain).font(.title2)
                        .help("Equalizer")
                        .popover(isPresented: $isEqualizerShown) { MacEqualizerPanel(equalizer: model.equalizer) }
                }
                Button("Visualizer", systemImage: "waveform") { isVisualizerShown = true }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.title2)
                    .help("Visualizer")
                MacAirPlayPicker().frame(width: 28, height: 28).help("AirPlay")
            }
            Spacer()
        }
    }

    private func favoriteButton(_ song: Song) -> some View {
        let isFavorite = library.stars.isStarred(.song(id: song.id), fromServer: song.isStarred)
        return Button {
            Task { await library.stars.toggle(.song(id: song.id), fromServer: song.isStarred) }
        } label: {
            Label(isFavorite ? "Unfavorite" : "Favorite", systemImage: isFavorite ? "heart.fill" : "heart")
                .labelStyle(.iconOnly)
                .font(.title2)
                .foregroundStyle(isFavorite ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
        }
        .buttonStyle(.plain)
        .help(isFavorite ? "Remove from Favorites" : "Add to Favorites")
    }

    private func ratingMenu(_ song: Song) -> some View {
        let target = StarTarget.song(id: song.id)
        let stars = library.ratings.stars(target, fromServer: song.userRating) ?? 0
        return Menu {
            if library.settings.settings.useSimplifiedRating {
                ForEach(Rating.allCases, id: \.self) { rating in
                    Button(rating.title) { Task { await library.ratings.choose(rating, for: target, fromServer: song.userRating) } }
                }
            } else {
                ForEach(1...5, id: \.self) { count in
                    Button(String(repeating: "★", count: count)) {
                        Task { await library.ratings.choose(stars: count, for: target, fromServer: song.userRating) }
                    }
                }
            }
            Divider()
            Button("Clear Rating") { Task { await library.ratings.clear(target, fromServer: song.userRating) } }
        } label: {
            Label("Rating", systemImage: stars > 0 ? "star.fill" : "star")
                .labelStyle(.iconOnly)
                .font(.title2)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Rate this song")
    }
}

/// The song's lyrics. A timed song's current line is highlighted and kept in view.
struct MacLyrics: View {
    let library: Library
    let song: Song
    @State private var isShowingNoMore = false
    private var engine: PlaybackEngine { library.engine }

    var body: some View {
        Group {
            switch library.lyrics.state {
            case .loaded(let lyrics): lines(lyrics)
            case .loading, .idle: ProgressView()
            case .instrumental: message("Instrumental", symbol: "music.quarternote.3")
            case .radio: message("Radio streams have no lyrics.", symbol: "dot.radiowaves.left.and.right")
            case .none(let note): message(note ?? "No lyrics found.", symbol: "text.quote")
            case .failed(let text): message(text, symbol: "exclamationmark.triangle")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomTrailing) {
            if case .loaded = library.lyrics.state {
                Button(library.lyrics.isTryingAnother ? "Looking…" : "Wrong Lyrics?") {
                    Task { if await library.lyrics.tryAnother() == .noMore { isShowingNoMore = true } }
                }
                .disabled(library.lyrics.isTryingAnother || !library.settings.settings.findLyricsOnline)
                .help(library.settings.settings.findLyricsOnline ? "Try another match from LRCLIB" : "Turn on Find Lyrics Online in Settings")
                .padding(16)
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

    private func message(_ text: String, symbol: String) -> some View {
        ContentUnavailableView(text, systemImage: symbol)
    }

    private func lines(_ lyrics: Lyrics) -> some View {
        let current = lyrics.isSynced ? lyrics.lineIndex(at: engine.position) : nil
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(lyrics.lines) { line in
                        Text(line.isBreak ? " " : line.text)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(current == nil || current == line.id ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
                            .id(line.id)
                            .onTapGesture {
                                if let start = line.start { engine.seek(to: start) }
                            }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(40)
            }
            .onChange(of: current) { _, line in
                guard let line else { return }
                withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(line, anchor: .center) }
            }
        }
    }
}
