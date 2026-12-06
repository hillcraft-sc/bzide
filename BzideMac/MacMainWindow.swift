import NavidromeCore
import SwiftUI

/// What the panel on the right shows.
enum SidePanel { case queue, lyrics }

/// Where the sidebar can go.
private enum Place: Hashable {
    case nowPlaying, albums, artists, favorites, genres, history
    case playlist(String)
    case radio, downloads, wishlist
}

/// The window: a sidebar of the library, the page on the right, playback in
/// a bar along the bottom, and the queue in a panel that opens from the right.
struct MacMainWindow: View {
    let model: AppModel
    let library: Library
    @State private var place: Place? = .albums
    @State private var searchText = ""
    @State private var isSearchPresented = false
    @State private var sidePanel: SidePanel?
    @State private var path = NavigationPath()
    @State private var isAskingForStations = false
    @State private var renaming: Playlist?
    @State private var renameText = ""
    @State private var deleting: Playlist?
    @State private var isNamingNew = false
    @State private var newName = ""

    private var editor: PlaylistEditor { library.playlistEditor }

    private var playlists: [Playlist] {
        if case .loaded(let all) = editor.playlists { all.filter { !editor.deletedIDs.contains($0.id) } } else { [] }
    }

    var body: some View {
        VStack(spacing: 0) {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            NavigationStack(path: $path) {
                page
                    .navigationDestination(for: String.self) { MacAlbumPage(library: library, albumID: $0) }
                    .navigationDestination(for: ArtistRoute.self) { MacArtistPage(library: library, artistID: $0.id) }
            }
            .id(place)
            .environment(\.macNavigator, MacNavigator(album: { go(to: $0) }, artist: { go(to: ArtistRoute(id: $0)) }))
            .inspector(isPresented: Binding(get: { sidePanel != nil }, set: { if !$0 { sidePanel = nil } })) {
                Group {
                    switch sidePanel {
                    case .queue, nil: MacQueuePanel(library: library)
                    case .lyrics: MacLyricsPanel(library: library)
                    }
                }
                .inspectorColumnWidth(min: 260, ideal: 320, max: 560)
            }
        }
        .searchable(text: $searchText, isPresented: $isSearchPresented, placement: .sidebar, prompt: "Search")
        MacPlayerBar(model: model, library: library, sidePanel: $sidePanel, openNowPlaying: { place = .nowPlaying; searchText = "" })
            .environment(\.macNavigator, MacNavigator(album: { go(to: $0) }, artist: { go(to: ArtistRoute(id: $0)) }))
        }
        .sheet(item: Binding(get: { library.addToPlaylist.pending }, set: { library.addToPlaylist.pending = $0 })) {
            MacAddToPlaylistSheet(library: library, pending: $0)
        }
        .sheet(item: Binding(get: { songInfo }, set: { if $0 == nil { library.info.pending = nil } })) {
            MacSongInfo(song: $0)
        }
        .alert("Find Stations Online", isPresented: $isAskingForStations) {
            Button("Turn On and Spin") {
                library.settings.settings.findStationsOnline = true
                Task { await library.spinTheDialNow() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Spin the Dial finds stations on Radio Browser (radio-browser.info). Turning on Find Stations Online sends it the genre and settings for each spin, never your listening history.")
        }
        .task { await editor.loadPlaylists() }
        .onChange(of: editor.revision) { Task { await editor.loadPlaylists() } }
        .alert("New Playlist", isPresented: $isNamingNew) {
            TextField("Name", text: $newName)
            Button("Create") { Task { await editor.create(named: newName, with: []) } }
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename Playlist", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                if let playlist = renaming { Task { await editor.rename(playlist, to: renameText) } }
            }
            .disabled(renameText.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \"\(deleting?.name ?? "")\"?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { playlist in
            Button("Delete Playlist", role: .destructive) {
                if place == .playlist(playlist.id) { place = .albums }
                Task { await editor.delete(playlist) }
            }
        } message: { _ in
            Text("The playlist is deleted from your server. Its songs aren't touched.")
        }
        .alert("Couldn't Save Playlist", isPresented: Binding(get: { editor.error != nil && library.addToPlaylist.pending == nil }, set: { if !$0 { editor.dismissError() } })) {
            Button("OK") { editor.dismissError() }
        } message: {
            Text(editor.error ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: .bzideFocusSearch)) { _ in isSearchPresented = true }
        // The space bar plays and pauses wherever focus is in the window,
        // unless a text field wants it for typing.
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.space) {
            library.engine.togglePlayPause()
            return .handled
        }
    }

    @ViewBuilder private func playlistMenu(_ playlist: Playlist) -> some View {
        Button("Play", systemImage: "play.fill") { Task { await library.quickActions.perform(.play, on: .playlist(id: playlist.id)) } }
        Button("Shuffle", systemImage: "shuffle") { Task { await library.quickActions.perform(.shuffle, on: .playlist(id: playlist.id)) } }
        Button("Play Next", systemImage: "text.insert") { Task { await library.quickActions.perform(.playNext, on: .playlist(id: playlist.id)) } }
        Button("Add to Queue", systemImage: "text.append") { Task { await library.quickActions.perform(.addToQueue, on: .playlist(id: playlist.id)) } }
        Divider()
        if let stored = library.downloads.collection(id: DownloadCollection.id(.playlist, serverID: playlist.id)) {
            Button("Remove Download", systemImage: "trash") { library.downloads.remove(collectionID: stored.id) }
        } else {
            Button("Download", systemImage: "arrow.down.circle") { Task { await library.quickActions.perform(.download, on: .playlist(id: playlist.id)) } }
        }
        if editor.isOwned(playlist) {
            Divider()
            Button("Rename…", systemImage: "pencil") { renameText = playlist.name; renaming = playlist }
            Toggle("Share Playlist", systemImage: "person.2", isOn: Binding(
                get: { playlist.isPublic == true },
                set: { shared in Task { await editor.setShared(playlist, shared) } }
            ))
            Button("Delete Playlist…", systemImage: "trash", role: .destructive) { deleting = playlist }
        }
    }

    /// The song Song Info was asked for, if that's what's pending.
    private var songInfo: Song? {
        if case .song(let song) = library.info.pending { song } else { nil }
    }

    private var sidebar: some View {
        List(selection: $place) {
            Section {
                Label("Now Playing", systemImage: "play.circle").tag(Place.nowPlaying)
            }
            Section("Library") {
                Label("Albums", systemImage: "square.stack").tag(Place.albums)
                Label("Artists", systemImage: "music.mic").tag(Place.artists)
                Label("Favorites", systemImage: "heart").tag(Place.favorites)
                Label("Genres", systemImage: "guitars").tag(Place.genres)
                Label("Recently Played", systemImage: "clock").tag(Place.history)
            }
            Section("Mixes") {
                mixButton("Random Mix", "shuffle", isBusy: library.randomMix.isLoading) { await library.randomMix.start() }
                mixButton("Mix My Cuts", "flame", isBusy: library.spinOff.isStarting) { await library.spinOff.startRated() }
                mixButton("Spin the Dial", "dial.medium", isBusy: library.spinTheDial.isSpinning) {
                    if library.settings.settings.findStationsOnline {
                        await library.spinTheDialNow()
                    } else {
                        isAskingForStations = true
                    }
                }
            }
            Section("Discover") {
                Label("Radio", systemImage: "dot.radiowaves.left.and.right").tag(Place.radio)
                Label("Downloads", systemImage: "arrow.down.circle").tag(Place.downloads)
                Label("Wishlist", systemImage: "star.square.on.square").tag(Place.wishlist)
            }
            Section {
                ForEach(playlists) { playlist in
                    Label(playlist.name.isEmpty ? "Untitled" : playlist.name, systemImage: "music.note.list")
                        .tag(Place.playlist(playlist.id))
                        .contextMenu { playlistMenu(playlist) }
                }
            } header: {
                HStack {
                    Text("Playlists")
                    Spacer()
                    Button("New Playlist", systemImage: "plus") { newName = ""; isNamingNew = true }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .help("New Playlist")
                }
            }
        }
        .listStyle(.sidebar)
    }

    /// Opens an album or artist page, on top of the album grid or the artists list.
    private func go<Route: Hashable>(to route: Route) {
        searchText = ""
        place = route is ArtistRoute ? .artists : .albums
        Task {
            // The stack is rebuilt for the new place first.
            try? await Task.sleep(for: .milliseconds(80))
            path = NavigationPath([route])
        }
    }

    /// A button that starts a mix playing, rather than a place to go.
    private func mixButton(_ title: String, _ symbol: String, isBusy: Bool, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                if isBusy { ProgressView().controlSize(.small) }
            }
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
    }

    @ViewBuilder private var page: some View {
        if !searchText.isEmpty {
            MacSearchResults(library: library, query: searchText)
        } else {
            switch place ?? .albums {
            case .nowPlaying: MacNowPlaying(model: model, library: library, showsLyrics: sidePanel != .lyrics)
            case .albums: MacAlbumGrid(library: library)
            case .artists: MacArtists(library: library)
            case .favorites: MacFavorites(library: library)
            case .playlist(let id): MacPlaylistPage(library: library, playlistID: id).id(id)
            case .genres: MacGenres(library: library)
            case .history: MacRecentlyPlayed(library: library)
            case .radio: MacRadio(library: library)
            case .downloads: MacDownloads(library: library)
            case .wishlist: MacWishlist(library: library)
            }
        }
    }
}

/// The bar along the bottom of the window, laid out as in Music: shuffle,
/// transport and repeat on the left; what's playing, favorite and progress in
/// the middle; the song's menu, lyrics, queue and AirPlay on the right.
struct MacPlayerBar: View {
    let model: AppModel
    let library: Library
    @Binding var sidePanel: SidePanel?
    let openNowPlaying: () -> Void

    private var engine: PlaybackEngine { library.engine }
    @State private var scrubPosition: Double?
    @State private var isEqualizerShown = false
    @State private var isVisualizerShown = false
    @Environment(\.macNavigator) private var navigator

    var body: some View {
        HStack(spacing: 16) {
            transport.frame(width: 230)
            nowPlaying.frame(maxWidth: .infinity)
            tools.frame(width: 230, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .sheet(isPresented: $isVisualizerShown) {
            VisualizerView(model: model, engine: engine).frame(minWidth: 800, minHeight: 560)
        }
    }

    // MARK: Left

    private var transport: some View {
        HStack(spacing: 18) {
            Button("Shuffle", systemImage: "shuffle") { engine.toggleShuffle() }
                .foregroundStyle(engine.isShuffled ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            Button("Previous", systemImage: "backward.fill") { engine.previous() }
            Button(engine.status.isActive ? "Pause" : "Play", systemImage: engine.status.isActive ? "pause.fill" : "play.fill") {
                engine.togglePlayPause()
            }
            .font(.title)
            Button("Next", systemImage: "forward.fill") { engine.next() }
                .disabled(!engine.canGoNext)
            Button("Repeat", systemImage: engine.repeatMode == .one ? "repeat.1" : "repeat") { engine.cycleRepeatMode() }
                .foregroundStyle(engine.repeatMode == .off ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.title3)
        .disabled(engine.queue.isEmpty)
    }

    // MARK: Middle

    private var nowPlaying: some View {
        HStack(spacing: 10) {
            Button(action: openNowPlaying) {
                MacCover(library: library, coverArtID: engine.currentCoverArtID, corner: 4)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(engine.queue.isEmpty)
            VStack(spacing: 2) {
                HStack(spacing: 6) {
                    Text(engine.currentTitle ?? "Not Playing").font(.callout.weight(.medium)).lineLimit(1)
                    if let song = engine.queue.current?.song, !song.isLive { favoriteStar(song) }
                }
                if let song = engine.queue.current?.song {
                    Text([song.artist, song.album].compactMap { $0 }.joined(separator: " — "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                slider
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: 620)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }

    private func favoriteStar(_ song: Song) -> some View {
        let isFavorite = library.stars.isStarred(.song(id: song.id), fromServer: song.isStarred)
        return Button(isFavorite ? "Unfavorite" : "Favorite", systemImage: isFavorite ? "star.fill" : "star") {
            Task { await library.stars.toggle(.song(id: song.id), fromServer: song.isStarred) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.caption)
        .foregroundStyle(isFavorite ? AnyShapeStyle(.yellow) : AnyShapeStyle(.secondary))
        .help(isFavorite ? "Remove from Favorites" : "Add to Favorites")
    }

    @ViewBuilder private var slider: some View {
        if let duration = engine.duration, duration > 0, !engine.isLive {
            HStack(spacing: 6) {
                Text(time(scrubPosition ?? engine.position)).monospacedDigit().font(.caption2).foregroundStyle(.secondary)
                Slider(value: Binding(get: { scrubPosition ?? min(engine.position, duration) }, set: { scrubPosition = $0 }), in: 0...duration) { editing in
                    if !editing, let target = scrubPosition {
                        engine.seek(to: target)
                        scrubPosition = nil
                    }
                }
                .controlSize(.mini)
                .accessibilityLabel("Position")
                Text("-" + time(max(duration - (scrubPosition ?? engine.position), 0))).monospacedDigit().font(.caption2).foregroundStyle(.secondary)
            }
        } else {
            Color.clear.frame(height: 10)
        }
    }

    // MARK: Right

    private var tools: some View {
        HStack(spacing: 16) {
            if let song = engine.queue.current?.song {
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
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .popover(isPresented: $isEqualizerShown, arrowEdge: .top) { MacEqualizerPanel(equalizer: model.equalizer) }
                .help("More")
            }
            Button("Lyrics", systemImage: "quote.bubble") { sidePanel = sidePanel == .lyrics ? nil : .lyrics }
                .foregroundStyle(sidePanel == .lyrics ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .help("Lyrics")
            Button("Up Next", systemImage: "list.bullet") { sidePanel = sidePanel == .queue ? nil : .queue }
                .foregroundStyle(sidePanel == .queue ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .help("Up Next")
            MacAirPlayPicker().frame(width: 24, height: 24).help("AirPlay")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.title3)
    }

    private func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}

/// The queue: what's playing and what's next. Double-click to jump.
struct MacQueuePanel: View {
    let library: Library
    private var engine: PlaybackEngine { library.engine }

    var body: some View {
        List {
            if let current = engine.queue.current {
                Section("Now Playing") { row(current) }
            }
            Section("Up Next") {
                ForEach(engine.queue.upNext) { entry in
                    row(entry)
                        .onTapGesture(count: 2) { engine.jump(to: entry.id) }
                        .contextMenu {
                            Button("Remove from Queue", systemImage: "minus.circle") { engine.removeFromQueue(entry.id) }
                        }
                }
            }
        }
        .listStyle(.inset)
    }

    private func row(_ entry: QueueEntry) -> some View {
        HStack(spacing: 10) {
            MacCover(library: library, coverArtID: entry.song.coverArtID, corner: 4)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading) {
                Text(entry.song.title).lineLimit(1)
                Text(entry.song.artist ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// The lyrics of the song playing, in the panel on the right.
struct MacLyricsPanel: View {
    let library: Library

    var body: some View {
        if let song = library.engine.queue.current?.song {
            MacLyrics(library: library, song: song)
        } else {
            ContentUnavailableView("Nothing Playing", systemImage: "quote.bubble")
        }
    }
}
