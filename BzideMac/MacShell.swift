import NavidromeCore
import SwiftUI

/// What to show for what's connected, as on the iPhone (`ContentView`): asking
/// what to connect, the music library, or the audiobook-only app.
struct MacRootView: View {
    let model: AppModel

    var body: some View {
        Group {
            switch AppEntry.screen(hasMusicServer: model.library != nil, hasBookServer: model.audiobooks.isConnected) {
            case .music:
                if let library = model.library { MacMusicShell(model: model, library: library) }
            case .booksOnly:
                BookOnlyRootView(model: model)
            case .welcome:
                WelcomeView(model: model)
            }
        }
        // The widgets draw in the app's theme.
        .onChange(of: model.appearance.settings, initial: true) { _, settings in
            WidgetBridge.shareTheme(settings)
        }
    }
}

/// Where the sidebar can go. Each is one of the iPhone's screens, shown in a
/// window's detail pane with the same navigation inside.
private enum MacDestination: String, Hashable, CaseIterable, Identifiable {
    case home, artists, albums, playlists, genres, favorites, history, radio, downloads, wishlist, search, audiobooks

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Library"
        case .artists: "Artists"
        case .albums: "Albums"
        case .playlists: "Playlists"
        case .genres: "Genres"
        case .favorites: "Favorites"
        case .history: "Recently Played"
        case .radio: "Radio"
        case .downloads: "Downloads"
        case .wishlist: "Wishlist"
        case .search: "Search"
        case .audiobooks: "Audiobooks"
        }
    }

    var symbol: String {
        switch self {
        case .home: "music.note.house"
        case .artists: "music.microphone"
        case .albums: "square.stack"
        case .playlists: "music.note.list"
        case .genres: "guitars"
        case .favorites: "heart"
        case .history: "clock"
        case .radio: "dot.radiowaves.left.and.right"
        case .downloads: "arrow.down.circle"
        case .wishlist: "star.square.on.square"
        case .search: "magnifyingglass"
        case .audiobooks: "books.vertical"
        }
    }
}

/// Signed in to a music server: a sidebar of the library's screens, the mini
/// player along the bottom, and Now Playing over it.
struct MacMusicShell: View {
    let model: AppModel
    let library: Library
    @State private var selection: MacDestination? = .home
    @State private var isNowPlayingOpen = false
    @State private var searchFocusRequest = 0
    @Environment(\.scenePhase) private var scenePhase

    private var isBookActive: Bool { model.activePlayback?.source == .book }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 220)
        } detail: {
            NavigationStack {
                detail
                    .libraryDestinations(library)
            }
            // A new stack for each sidebar choice, as the iPhone has one per tab.
            .id(selection)
            .queueOffer(library.queueSync)
        }
        .safeAreaInset(edge: .bottom) { player }
        .nowPlaying(isPresented: $isNowPlayingOpen) {
            nowPlaying
                .frame(minWidth: 720, minHeight: 640)
        }
        .addToPlaylistSheet(library, isEnabled: !isNowPlayingOpen)
        .playlistPrompts(library, isEnabled: !isNowPlayingOpen)
        .infoSheet(library, isEnabled: !isNowPlayingOpen)
        .appMessages(library, isEnabled: !isNowPlayingOpen)
        .environment(\.simplifiedRating, library.settings.settings.useSimplifiedRating)
        // A new normalization setting applies to the songs already lined up too.
        .onChange(of: library.settings.settings.volumeNormalization) {
            library.engine.refreshGains()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { saveQueueToServer() }
            guard phase == .active else { return }
            Task { await library.playlistRefresher.refreshAllIfDue() }
            // A queue saved since on another device or app is offered.
            Task { await library.queueSync?.checkServer() }
        }
        .onChange(of: library.settings.settings.syncQueueWithServer) { _, isOn in
            if !isOn { library.queueSync?.turnedOff() }
        }
        // The space bar plays and pauses wherever focus is in the window. A
        // menu shortcut with no modifier loses to the list that has focus,
        // which uses space itself, so it's handled here as the key travels up.
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.space) {
            library.engine.togglePlayPause()
            return .handled
        }
        .onReceive(NotificationCenter.default.publisher(for: .bzideFocusSearch)) { _ in
            selection = .search
            searchFocusRequest += 1
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $selection) {
            Section("Library") {
                ForEach([MacDestination.home, .artists, .albums, .playlists, .genres, .favorites, .history]) { item in
                    Label(item.title, systemImage: item.symbol).tag(item)
                }
            }
            Section("More") {
                ForEach([MacDestination.radio, .downloads, .wishlist, .search]) { item in
                    Label(item.title, systemImage: item.symbol).tag(item)
                }
            }
            if model.audiobooks.isConnected {
                Section("Audiobooks") {
                    Label(MacDestination.audiobooks.title, systemImage: MacDestination.audiobooks.symbol)
                        .tag(MacDestination.audiobooks)
                }
            }
        }
    }

    @ViewBuilder private var detail: some View {
        switch selection ?? .home {
        case .home: LibraryHome(model: model, library: library)
        case .artists: ArtistsView(library: library)
        case .albums: AlbumsView(library: library)
        case .playlists: PlaylistsView(library: library)
        case .genres: GenreGrid(library: library).navigationTitle("Genres")
        case .favorites: FavoritesView(library: library)
        case .history: HistoryView(library: library)
        case .radio: RadioView(library: library)
        case .downloads: DownloadsView(library: library)
        case .wishlist: WishlistView(library: library)
        case .search: SearchTabHome(model: model, library: library, focusRequest: searchFocusRequest)
        case .audiobooks: AudiobookLibraryView(model: model)
        }
    }

    // MARK: - Player

    @ViewBuilder private var player: some View {
        if isBookActive {
            BookMiniPlayer(engine: model.books, client: model.audiobooks.client) { isNowPlayingOpen = true }
        } else {
            MiniPlayer(library: library) { isNowPlayingOpen = true }
        }
    }

    @ViewBuilder private var nowPlaying: some View {
        if isBookActive {
            BookNowPlayingView(engine: model.books, client: model.audiobooks.client, sleepTimer: model.bookSleepTimer)
        } else {
            NowPlayingView(model: model, library: library)
        }
    }

    /// With the position, before the app is hidden or quit.
    private func saveQueueToServer() {
        guard let sync = library.queueSync else { return }
        let task = BackgroundTask(name: "Save Queue")
        Task {
            await sync.saveNow()
            task.end()
        }
    }
}

extension Notification.Name {
    /// ⌘F: go to Search and focus its field.
    static let bzideFocusSearch = Notification.Name("BzideFocusSearch")
}
