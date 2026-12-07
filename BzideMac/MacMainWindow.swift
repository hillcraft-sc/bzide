import AppKit
import NavidromeCore
import SwiftUI

/// Where the sidebar can go.
enum Place: Hashable {
    case home, albums, artists, favorites, genres, history
    case booksHome, allBooks, authors, series, downloadedBooks
    case playlist(String)
    case radio, downloads, wishlist
}

/// The window: a sidebar of the library, the page on the right, playback in
/// a bar along the bottom, and the queue in a panel that opens from the right.
struct MacMainWindow: View {
    let model: AppModel
    let library: Library
    @State private var place: Place? = .home
    /// Whether the sidebar has the keyboard, so the arrow keys move its selection.
    @FocusState private var isSidebarFocused: Bool
    @State private var searchText = ""
    @State private var isSearchPresented = false
    /// The player screen over the window, and the tab it last showed.
    @State private var playerScreen: PlayerTab?
    @State private var lastTab: PlayerTab = .lyrics
    @State private var isBookPlayerOpen = false

    private var isBookActive: Bool { model.activePlayback?.source == .book && model.books.book != nil }
    @State private var path = NavigationPath()
    @State private var isAskingForStations = false
    @Environment(\.openSettings) private var openSettings
    @State private var columns = NavigationSplitViewVisibility.automatic
    @State private var columnsBeforePlayer = NavigationSplitViewVisibility.automatic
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
        NavigationSplitView(columnVisibility: $columns) {
            sidebar.macThemedBar(sidebar: true).navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            NavigationStack(path: $path) {
                page
                    .navigationDestination(for: String.self) { MacAlbumPage(library: library, albumID: $0) }
                    .navigationDestination(for: ArtistRoute.self) { MacArtistPage(library: library, artistID: $0.id) }
                    .navigationDestination(for: BookRoute.self) { route in
                        if let books = MacBookContext(model: model) { MacBookPage(context: books, summary: route.summary) }
                    }
                    .navigationDestination(for: AuthorRoute.self) { route in
                        if let books = MacBookContext(model: model) {
                            MacAllBooks(context: books, title: route.name, filter: .author(route.id), sort: .title)
                        }
                    }
                    .navigationDestination(for: SeriesRoute.self) { route in
                        if let books = MacBookContext(model: model) {
                            MacAllBooks(context: books, title: route.name, filter: .series(route.id), sort: .sequence)
                        }
                    }
            }
            .id(place)
            .macThemedContent()
            .environment(\.macNavigator, MacNavigator(album: { go(to: $0) }, artist: { go(to: ArtistRoute(id: $0)) }))
        }
        .searchable(text: $searchText, isPresented: $isSearchPresented, placement: .sidebar, prompt: "Search")
        if isBookActive {
            MacBookBar(model: model, isPlayerOpen: $isBookPlayerOpen)
        } else {
            MacPlayerBar(model: model, library: library, playerScreen: $playerScreen, lastTab: lastTab)
                .environment(\.macNavigator, MacNavigator(album: { go(to: $0) }, artist: { go(to: ArtistRoute(id: $0)) }))
        }
        }
        .toolbar(playerScreen == nil && !isBookPlayerOpen ? .automatic : .hidden, for: .windowToolbar)
        // Nothing under the player screen takes clicks or the pointer (the sidebar's
        // search field would turn the cursor into a text cursor over the close button).
        .allowsHitTesting(playerScreen == nil && !isBookPlayerOpen)
        .overlay {
            if isBookPlayerOpen && isBookActive {
                MacBookPlayerScreen(model: model, isOpen: $isBookPlayerOpen)
                    .transition(.opacity)
            } else if playerScreen != nil {
                MacPlayerScreen(model: model, library: library, tab: $playerScreen)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: playerScreen == nil)
        .onChange(of: playerScreen) { _, tab in if let tab { lastTab = tab } }
        // The sidebar is tucked away while a player screen covers the window, and comes back after.
        .onChange(of: playerScreen == nil && !isBookPlayerOpen) { _, isClosed in
            if isClosed {
                columns = columnsBeforePlayer
            } else {
                columnsBeforePlayer = columns
                columns = .detailOnly
            }
        }
        .sheet(item: Binding(get: { library.addToPlaylist.pending }, set: { library.addToPlaylist.pending = $0 })) {
            MacAddToPlaylistSheet(library: library, pending: $0)
        }
        .sheet(item: Binding(get: { songInfo }, set: { if $0 == nil { library.info.pending = nil } })) {
            MacSongInfo(song: $0)
        }
        .sheet(item: Binding(get: { stationInfo }, set: { if $0 == nil { library.info.pending = nil } })) { info in
            MacStationInfo(library: library, subject: info.subject, playing: info.playing)
        }
        .sheet(item: Binding(get: { onAirSongInfo }, set: { if $0 == nil { library.info.pending = nil } })) { request in
            MacOnAirSongInfo(library: library, song: request.song, details: request.details)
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
        #if DEBUG
        .task { await runScreenshotScript() }
        #endif
        .onKeyPress(.space) {
            // A text field being edited (search, rename) keeps its spaces.
            if NSApp.keyWindow?.firstResponder is NSText { return .ignored }
            if isBookActive { model.books.togglePlayPause() } else { library.engine.togglePlayPause() }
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
    private var onAirSongInfo: OnAirSongInfoRequest? {
        if case .onAirSong(let song, let details) = library.info.pending { OnAirSongInfoRequest(song: song, details: details) } else { nil }
    }

    private var stationInfo: StationInfoRequest? {
        if case .station(let subject, let playing) = library.info.pending { StationInfoRequest(subject: subject, playing: playing) } else { nil }
    }

    #if DEBUG
    /// Sets the window up for an App Store screenshot from launch arguments
    /// (`Shared/ScreenshotScript.swift`; `scripts/mac-screenshots.sh` takes the set).
    private func runScreenshotScript() async {
        if ScreenshotScript.screen != nil { ScreenshotScript.applySettings(model, library) }
        guard let screen = ScreenshotScript.screen,
              let album = await ScreenshotScript.playAlbum(library)
        else { return }
        switch screen {
        case .library: place = .home
        case .albums: place = .albums
        case .album:
            place = .albums
            try? await Task.sleep(for: .milliseconds(300))
            path = NavigationPath([album.id])
        case .artist:
            place = .artists
            if let artistID = album.artistID {
                try? await Task.sleep(for: .milliseconds(300))
                path = NavigationPath([ArtistRoute(id: artistID)])
            }
        case .nowPlaying: playerScreen = .queue
        case .lyrics, .visualizer: playerScreen = .lyrics
        case .findStations: place = .radio
        case .books, .bookPlayer: break
        }
    }
    #endif

    private var songInfo: Song? {
        if case .song(let song) = library.info.pending { song } else { nil }
    }

    private var sidebar: some View {
        List {
            Section("Library") {
                row("Home", "house", .home)
                row("Albums", "square.stack", .albums)
                row("Artists", "music.mic", .artists)
                row("Favorites", "heart", .favorites)
                row("Genres", "guitars", .genres)
                row("Recently Played", "clock", .history)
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
                row("Radio", "dot.radiowaves.left.and.right", .radio)
                row("Downloads", "arrow.down.circle", .downloads)
                row("Wishlist", "star.square.on.square", .wishlist)
            }
            if model.audiobooks.isConnected {
                Section("Audiobooks") {
                    row("Listen Now", "headphones", .booksHome)
                    row("All Books", "books.vertical", .allBooks)
                    row("Authors", "person.2", .authors)
                    row("Series", "rectangle.stack", .series)
                    if !model.bookDownloads.books.isEmpty {
                        row("Downloaded Books", "arrow.down.circle", .downloadedBooks)
                    }
                }
            }
            if !model.audiobooks.isConnected {
                Section("Audiobooks") {
                    MacSidebarRow(title: "Connect Audiobookshelf…", symbol: "books.vertical") {
                        UserDefaults.standard.set("audiobooks", forKey: "macSettingsTab")
                        openSettings()
                    }
                }
            }
            Section {
                ForEach(playlists) { playlist in
                    row(playlist.name.isEmpty ? "Untitled" : playlist.name, "music.note.list", .playlist(playlist.id))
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
        // The rows are drawn by hand (see MacSidebarRow), so the list's own arrow
        // keys are gone: up and down move through the places, skipping the mixes.
        .focusable()
        .focusEffectDisabled()
        .focused($isSidebarFocused)
        .onKeyPress(.upArrow) { moveSelection(by: -1) }
        .onKeyPress(.downArrow) { moveSelection(by: 1) }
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

    @ViewBuilder private var booksPage: some View {
        if let books = MacBookContext(model: model) {
            switch place {
            case .allBooks: MacAllBooks(context: books)
            case .authors: MacAuthors(context: books)
            case .series: MacSeries(context: books)
            case .downloadedBooks: MacDownloadedBooks(context: books)
            default: MacBooksHome(context: books)
            }
        } else {
            ProgressView().onAppear { Task { try? await model.audiobooks.refreshLibraries() } }
        }
    }

    /// The sidebar's places, top to bottom.
    private var navigablePlaces: [Place] {
        var places: [Place] = [.home, .albums, .artists, .favorites, .genres, .history, .radio, .downloads, .wishlist]
        if model.audiobooks.isConnected {
            places += [.booksHome, .allBooks, .authors, .series]
            if !model.bookDownloads.books.isEmpty { places.append(.downloadedBooks) }
        }
        places += playlists.map { .playlist($0.id) }
        return places
    }

    private func moveSelection(by step: Int) -> KeyPress.Result {
        // A text field being edited keeps its arrow keys.
        if NSApp.keyWindow?.firstResponder is NSText { return .ignored }
        let places = navigablePlaces
        guard !places.isEmpty else { return .ignored }
        let current = place.flatMap { places.firstIndex(of: $0) }
        let next = current.map { min(max($0 + step, 0), places.count - 1) } ?? (step > 0 ? 0 : places.count - 1)
        place = places[next]
        return .handled
    }

    /// A place to go: highlighted while it's showing.
    private func row(_ title: String, _ symbol: String, _ target: Place) -> some View {
        MacSidebarRow(title: title, symbol: symbol, isSelected: place == target) {
            place = target
            // So the arrow keys work straight after a click.
            isSidebarFocused = true
        }
    }

    /// A button that starts a mix playing, rather than a place to go.
    private func mixButton(_ title: String, _ symbol: String, isBusy: Bool, action: @escaping () async -> Void) -> some View {
        MacSidebarRow(title: title, symbol: symbol, isBusy: isBusy) { Task { await action() } }
    }

    @ViewBuilder private var page: some View {
        if !searchText.isEmpty {
            MacSearchResults(library: library, query: searchText, books: MacBookContext(model: model))
        } else {
            switch place ?? .home {
            case .home: MacHome(model: model, library: library) { place = $0 }
            case .albums: MacAlbumGrid(library: library)
            case .artists: MacArtists(library: library)
            case .favorites: MacFavorites(library: library)
            case .playlist(let id): MacPlaylistPage(library: library, playlistID: id).id(id)
            case .genres: MacGenres(library: library)
            case .history: MacRecentlyPlayed(library: library)
            case .booksHome, .allBooks, .authors, .series, .downloadedBooks: booksPage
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
    @Binding var playerScreen: PlayerTab?
    let lastTab: PlayerTab

    private var engine: PlaybackEngine { library.engine }
    @State private var scrubPosition: Double?
    @Environment(\.macNavigator) private var navigator

    var body: some View {
        HStack(spacing: 16) {
            transport.frame(width: 340, alignment: .leading)
            nowPlaying.frame(maxWidth: .infinity)
            tools.frame(width: 340, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .macThemedBar()
        .overlay(alignment: .top) { Divider() }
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
            Button { playerScreen = lastTab } label: {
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
        return Button(isFavorite ? "Unfavorite" : "Favorite", systemImage: isFavorite ? "heart.fill" : "heart") {
            Task { await library.stars.toggle(.song(id: song.id), fromServer: song.isStarred) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.caption)
        .foregroundStyle(isFavorite ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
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
            MacVolumeSlider(model: model)
            if let song = engine.queue.current?.song {
                MacMoreMenu(model: model, library: library, song: song)
            }
            Button("Lyrics", systemImage: "quote.bubble") { playerScreen = .lyrics }
                .help("Lyrics")
            Button("Up Next", systemImage: "list.bullet") { playerScreen = .queue }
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

/// A station's info being asked for, as a sheet item.
struct StationInfoRequest: Identifiable {
    let subject: StationInfoSubject
    let playing: URL?
    var id: String { subject.stream.absoluteString }
}

/// The on-air song's info being asked for, as a sheet item.
struct OnAirSongInfoRequest: Identifiable {
    let song: OnAirSong
    let details: OnAirDetails?
    var id: String { "\(song.artist)|\(song.title)" }
}
