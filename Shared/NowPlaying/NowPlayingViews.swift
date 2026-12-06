import AppIntents
import NavidromeCore
import SwiftUI

/// The strip above the tab bar: what's playing, play/pause, next. Tapping it
/// opens Now Playing.
struct MiniPlayer: View {
    let library: Library
    let open: () -> Void

    private var engine: PlaybackEngine { library.engine }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    ArtworkView(library: library, coverArtID: engine.currentCoverArtID, side: 32)
                    Text(engine.currentTitle ?? "Not Playing")
                        .lineLimit(1)
                        .foregroundStyle(engine.queue.isEmpty ? .secondary : .primary)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(engine.queue.isEmpty)

            Button(engine.status.isActive ? "Pause" : "Play",
                   systemImage: engine.status.isActive ? "pause.fill" : "play.fill") {
                engine.togglePlayPause()
            }
            .disabled(engine.queue.isEmpty)
            Button("Next", systemImage: "forward.fill") { engine.next() }
                .disabled(!engine.canGoNext)
        }
        .labelStyle(.tapTarget)
        .buttonStyle(.borderless)
        .font(.title3)
        .padding(.horizontal)
        // Its space is fixed (above the tab bar): beyond the largest standard
        // size the title would be cut to a few letters.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// Full-screen player: artwork, controls, and the queue.
struct NowPlayingView: View {
    let model: AppModel
    let library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var isVisualizerOpen = false
    @State private var isLyricsOpen = false
    @State private var isEqualizerOpen = false
    /// The saved stations, loaded while a dialed station plays, so Save
    /// Station shows only for one that isn't saved.
    @State private var savedStations: RadioStationsModel?
    /// The dialed station saved from here, which then reads "Saved".
    @State private var savedSongID: String?

    private var engine: PlaybackEngine { library.engine }

    /// For a dialed station, once the saved stations have loaded: whether
    /// it's saved (just now here, or already), or can be.
    private func saveState(_ song: Song) -> SaveStationButton.Status? {
        guard SpinTheDialModel.isDialed(song), let savedStations, case .loaded = savedStations.state,
              let savable = library.spinTheDial.savable(song) else { return nil }
        if savedSongID == song.id { return .justSaved }
        return savedStations.contains(stream: savable.stream) ? .alreadySaved : .unsaved
    }


    /// Song Info for the song a station is playing: the library's own, if
    /// it's in the library, else what MusicBrainz has (or just the title).
    private func openOnAirSongInfo() {
        if let match = library.onAir.match {
            library.info.open(.song(match))
        } else if let song = library.onAir.onAir {
            library.info.open(.onAirSong(song, library.onAirInfo.details))
        }
    }

    /// Station Info for the station playing.
    private func openStationInfo() {
        guard let song = engine.queue.current?.song else { return }
        let saved = (savedStations?.stations ?? []) + (savedStations?.phoneStations ?? [])
        guard let subject = StationInfoSubject.playing(
            song, saved: saved, tuned: library.spinTheDial.tuned?.station, announced: engine.streamTitle
        ) else { return }
        library.info.open(.station(subject, playing: song.liveStreamURL))
    }

    private var savableQueue: [Song] {
        engine.queue.entries.map(\.song).filter { !$0.isLive }
    }

    /// The space Now Playing has, for its layout and the cover's size.
    @State private var size: CGSize = .zero

    /// Two columns when wider than tall and wide enough for both.
    private var isWide: Bool { size.width > size.height && size.width >= 700 }

    private var leadingWidth: CGFloat { max(size.width * 0.5, 320) }

    /// About 72% of its column (280 points on a typical iPhone), never so big
    /// the controls fall out of view beside the queue.
    private var artworkSide: CGFloat {
        guard size != .zero else { return 280 }
        let column = isWide ? leadingWidth : size.width
        let limit = isWide ? min(420, size.height * 0.5) : 420
        return max(min(column * 0.72, limit), 140)
    }

    @ViewBuilder
    private func nowPlayingSection(_ artwork: String?) -> some View {
        Section {
            ArtworkView(library: library, coverArtID: artwork, side: artworkSide)
                // A fresh view for a new cover, so it never keeps the old one.
                .id(artwork)
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
            TransportControls(engine: engine, equalizer: model.equalizer, showsModeButtons: false)
            // The song a station is playing: in the library, or not (once
            // the search has said so), to add to the Wishlist.
            if engine.isLive, let match = library.onAir.match {
                InYourLibraryBadge(library: library, song: match)
                    .listRowSeparator(.hidden)
            } else if engine.isLive, let onAir = library.onAir.onAir, !library.onAir.isSearching {
                WishlistButton(library: library, song: onAir, station: engine.queue.current?.song.title)
                    .listRowSeparator(.hidden)
            }
            if let song = engine.queue.current?.song {
                // 44-point targets with less between them: the icons sit about
                // as far apart as before.
                HStack(spacing: 12) {
                    // A station isn't on the server, so it can't be favorited or
                    // rated, and has no lyrics or levels for the visualizer.
                    if !song.isLive {
                        MarkActions(library: library, target: .song(id: song.id), isStarred: song.isStarred, userRating: song.userRating)
                    }
                    AirPlayButton()
                        .frame(width: 44, height: 44)
                    if !song.isLive {
                        Button("Lyrics", systemImage: "quote.bubble") { isLyricsOpen = true }
                        if library.settings.settings.showsVisualizer {
                            Button("Visualizer", systemImage: "waveform") { isVisualizerOpen = true }
                        }
                    }
                }
                .labelStyle(.tapTarget)
                .font(.title3)
                // Like the transport controls: up to the largest standard size,
                // so all five fit and match (the AirPlay icon has a fixed size).
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                // Borderless, like the transport controls. With the default style a
                // button in a list row is drawn in the text color instead of the
                // accent, and takes taps anywhere in the row.
                .buttonStyle(.borderless)
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
                // A station Spin the Dial found, not saved yet.
                if let status = saveState(song), let savedStations {
                    SaveStationButton(library: library, song: song, stations: savedStations, status: status) {
                        savedSongID = song.id
                    }
                    .listRowSeparator(.hidden)
                }
            }
        }
        .themedRows()
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    /// Side by side, or stacked at the accessibility text sizes.
    private var queueHeaderLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout())
    }

    @ViewBuilder
    private var queueSection: some View {
        Section {
            QueueList(engine: engine, library: library)
        } header: {
            queueHeaderLayout {
                if let spinOff = engine.spinOff {
                    Label(spinOff.heading, systemImage: spinOff == .rated ? "flame" : "opticaldisc")
                        .lineLimit(1)
                } else {
                    Text("Queue")
                }
                // At the accessibility sizes, under the heading (see `queueHeaderLayout`).
                if !typeSize.isAccessibilitySize { Spacer() }
                if !engine.isLive {
                    QueueModeButtons(engine: engine)
                }
                if engine.queue.hasNext {
                    Button("Clear Up Next") { engine.clearUpNext() }
                        .font(.subheadline)
                        .textCase(nil)
                }
            }
        }
        .themedRows()
    }

    private var moreMenu: some View {
        Menu("More", systemImage: "ellipsis") {
            if let song = engine.queue.current?.song {
                SpinOffButton(library: library, song: song)
                SongInfoButton(library: library, song: song)
                Button("Equalizer", systemImage: "slider.vertical.3") { isEqualizerOpen = true }
                if let albumID = song.albumID {
                    AlbumInfoButton(library: library, albumID: albumID)
                }
                Section {
                    SongGoToLinks(song: song)
                }
            }
            Button("Save Queue as Playlist…", systemImage: "text.badge.plus") {
                library.addToPlaylist.open(savableQueue, title: "Save Queue")
            }
            .disabled(savableQueue.isEmpty)
        }
    }

    var body: some View {
        // Read here, not inside the list's rows: a list builds its rows apart
        // from the body, and a cover arriving alone (the station's song looked
        // up) wouldn't redraw them.
        let artwork = engine.currentCoverArtID
        NavigationStack {
            Group {
                if isWide {
                    // Wider than tall with room to spare (the inner display of
                    // iPhone Duo, landscape, iPad): what's playing on one side,
                    // the queue on the other.
                    HStack(spacing: 0) {
                        List { nowPlayingSection(artwork) }
                            .listStyle(.plain)
                            .themedList()
                            // Room before the divider: in landscape the other
                            // side already has the Dynamic Island's margin.
                            .safeAreaPadding(.trailing, 20)
                            .frame(width: leadingWidth)
                        Divider()
                        List { queueSection }
                            .listStyle(.plain)
                            .themedList()
                            .safeAreaPadding(.leading, 8)
                    }
                } else {
                    List {
                        nowPlayingSection(artwork)
                        queueSection
                    }
                    .listStyle(.plain)
                    .themedList()
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .toolbar {
                // Closes the sheet on an iPhone; on a Mac, Now Playing is a screen in the window.
                #if os(iOS)
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "chevron.down") { dismiss() }
                }
                #endif
                ToolbarItem(placement: .primaryAction) {
                    SleepTimerMenu(timer: library.sleepTimer, isLive: engine.isLive)
                }
                // Nothing in the menu applies to a radio station; it has Station Info instead.
                ToolbarItem(placement: .primaryAction) {
                    if engine.isLive {
                        Menu("Info", systemImage: "info.circle") {
                            Button("Station Info", systemImage: "antenna.radiowaves.left.and.right", action: openStationInfo)
                            Button("Song Info", systemImage: "music.note", action: openOnAirSongInfo)
                                .disabled(library.onAir.onAir == nil)
                        }
                    } else {
                        moreMenu
                    }
                }
            }
            .libraryDestinations(library)
            .task(id: engine.queue.current?.song.id) {
                // Here, on the screen, which always exists: a task on the button
                // itself wouldn't run while it shows nothing.
                guard let song = engine.queue.current?.song, song.isLive else { return }
                let stations = savedStations ?? library.radioStationsModel()
                savedStations = stations
                await stations.load()
            }
            .addToPlaylistSheet(library)
            .infoSheet(library)
            // The app's messages here while Now Playing is on top (not
            // while the visualizer or Lyrics covers it: they show them).
            .appMessages(library, isEnabled: !isVisualizerOpen && !isLyricsOpen)
            #if DEBUG
            .task {
                isVisualizerOpen = ScreenshotScript.screen == .visualizer
                isLyricsOpen = ScreenshotScript.screen == .lyrics
            }
            #endif
            .fullScreenCoverOrSheet(isPresented: $isVisualizerOpen) {
                VisualizerView(model: model, engine: engine)
            }
            .sheet(isPresented: $isEqualizerOpen) {
                NavigationStack {
                    EqualizerView(equalizer: model.equalizer, engine: engine)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done", systemImage: "checkmark") { isEqualizerOpen = false }
                            }
                        }
                }
                .presentationDetents([.medium, .large])
            }
            .fullScreenCoverOrSheet(isPresented: $isLyricsOpen) {
                LyricsView(library: library)
            }
            // Tells Siri which song this screen is about ("add this to my
            // running playlist").
            .userActivity("com.erichebert.musicapp.nowPlaying", isActive: engine.queue.current.map { !$0.song.isLive } ?? false) { activity in
                guard let song = engine.queue.current?.song, !song.isLive else { return }
                activity.title = song.title
                activity.appEntityIdentifier = EntityIdentifier(for: SongEntity.self, identifier: song.id)
            }
        }
    }
}

/// Under a station's controls when the song it's playing is in the library:
/// play your copy instead, or open its album.
private struct InYourLibraryBadge: View {
    let library: Library
    let song: Song

    var body: some View {
        Menu {
            Button("Play It Now", systemImage: "play.fill") {
                library.engine.play(songs: [song])
            }
            if let albumID = song.albumID {
                NavigationLink(value: LibraryRoute.album(id: albumID)) {
                    Label("Go to Album", systemImage: "square.stack")
                }
            }
        } label: {
            Label("In Your Library", systemImage: "music.note.house")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(.tint.opacity(0.15), in: .capsule)
                .tapTarget()
        }
        .frame(maxWidth: .infinity)
        .accessibilityHint("\(song.title) by \(song.artist ?? "an unknown artist") is in your library")
    }
}

/// Under a station's controls when the song it's playing isn't in the
/// library: add it to the Wishlist, or see that it's there.
private struct WishlistButton: View {
    let library: Library
    let song: OnAirSong
    let station: String?

    var body: some View {
        Group {
            if library.wishlist.contains(song) {
                Label("Tagged", systemImage: "checkmark")
                    .foregroundStyle(.secondary)
            } else {
                Button("Tag Song", systemImage: "tag") {
                    library.wishlist.add(song, station: station, details: library.onAirInfo.details)
                }
                .buttonStyle(.bordered)
                // Large: Apple's 44-point minimum to tap.
                .controlSize(.large)
            }
        }
        .font(.subheadline.weight(.semibold))
        .frame(maxWidth: .infinity)
    }
}

extension RepeatMode {
    /// The repeat button's spoken name.
    var title: String {
        switch self {
        case .off: "Repeat Off"
        case .all: "Repeat All"
        case .one: "Repeat One"
        }
    }
}

/// Shuffle and repeat, in the queue's header: they act on the queue, and
/// that keeps the buttons under the progress bar to the few that play.
struct QueueModeButtons: View {
    let engine: PlaybackEngine

    var body: some View {
        HStack(spacing: 0) {
            Button(engine.isShuffled ? "Shuffle On" : "Shuffle Off", systemImage: "shuffle") {
                engine.toggleShuffle()
            }
            .foregroundStyle(engine.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            Button(engine.repeatMode.title, systemImage: engine.repeatMode == .one ? "repeat.1" : "repeat") {
                engine.cycleRepeatMode()
            }
            .foregroundStyle(engine.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
        }
        .labelStyle(.tapTarget)
        .buttonStyle(.borderless)
        .textCase(nil)
        .disabled(engine.queue.isEmpty)
    }
}
