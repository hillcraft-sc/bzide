import NavidromeCore
import SwiftUI

/// A pushed artist page.
struct ArtistRoute: Hashable { let id: String }

/// Artists in one list, filling the window; choosing one opens its page.
struct MacArtists: View {
    let library: Library
    @State private var model: LoadModel<[ArtistSection]>

    init(library: Library) {
        self.library = library
        _model = State(initialValue: library.artistsModel())
    }

    var body: some View {
        Group {
            if let sections = model.value {
                List {
                    ForEach(sections, id: \.name) { section in
                        Section(section.name) {
                            ForEach(section.artists) { artist in
                                NavigationLink(value: ArtistRoute(id: artist.id)) {
                                    HStack(spacing: 12) {
                                        MacCover(library: library, coverArtID: artist.coverArtID, corner: 18, placeholder: "person.fill")
                                            .frame(width: 36, height: 36)
                                        Text(artist.name)
                                        Spacer()
                                        if let count = artist.albumCount {
                                            Text("\(count) albums").foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            } else if case .failed(let message) = model.state {
                ContentUnavailableView("Couldn't Load Artists", systemImage: "exclamationmark.triangle", description: Text(message))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Artists")
        .task { await model.load() }
    }
}

struct MacArtistPage: View {
    let library: Library
    @State private var model: LoadModel<Artist>

    init(library: Library, artistID: String) {
        self.library = library
        _model = State(initialValue: library.artistModel(id: artistID))
    }

    var body: some View {
        ScrollView {
            if let artist = model.value {
                VStack(alignment: .leading, spacing: 0) {
                    Text(artist.name).font(.largeTitle.bold()).padding([.horizontal, .top], 24)
                    MacAlbumFlow(library: library, albums: artist.albums)
                }
            } else {
                ProgressView().padding(80)
            }
        }
        .task { await model.load() }
    }
}

struct MacPlaylistPage: View {
    let library: Library
    @State private var model: LoadModel<Playlist>
    @State private var editor: PlaylistSongEditor
    private let playlistID: String

    init(library: Library, playlistID: String) {
        self.library = library
        self.playlistID = playlistID
        _model = State(initialValue: library.playlistModel(id: playlistID))
        _editor = State(initialValue: library.playlistSongEditor(id: playlistID))
    }

    var body: some View {
        Group {
            if let playlist = model.value {
                let songs = editor.shown(playlist.songs)
                VStack(spacing: 0) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(playlist.name).font(.title.bold())
                            Text("\(songs.count) songs").foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let error = editor.error { Text(error).font(.caption).foregroundStyle(.red) }
                        Button("Play", systemImage: "play.fill") { library.engine.play(songs: songs) }
                        Button("Shuffle", systemImage: "shuffle") { library.engine.playShuffled(songs) }
                    }
                    .controlSize(.large)
                    .padding(20)
                    Divider()
                    MacSongTable(library: library, songs: songs) { ids in
                        AnyView(editActions(ids, in: songs, owned: library.playlistEditor.isOwned(playlist)))
                    }
                    .disabled(editor.isSaving)
                }
            } else {
                ProgressView()
            }
        }
        .task { await model.load() }
    }

    @ViewBuilder private func editActions(_ ids: Set<String>, in songs: [Song], owned: Bool) -> some View {
        if owned {
            let offsets = IndexSet(songs.indices.filter { ids.contains(songs[$0].id) })
            Button("Move to Top", systemImage: "arrow.up.to.line") { move(offsets, to: 0, in: songs) }
                .disabled(offsets.isEmpty || offsets.first == 0)
            Button("Move Up", systemImage: "arrow.up") { move(offsets, to: max((offsets.first ?? 0) - 1, 0), in: songs) }
                .disabled(offsets.isEmpty || offsets.first == 0)
            Button("Move Down", systemImage: "arrow.down") { move(offsets, to: (offsets.last ?? 0) + 2, in: songs) }
                .disabled(offsets.isEmpty || offsets.last == songs.count - 1)
            Button("Remove from Playlist", systemImage: "minus.circle", role: .destructive) {
                Task { await editor.remove(atOffsets: offsets, from: songs) { await model.load() } }
            }
        }
    }

    private func move(_ offsets: IndexSet, to destination: Int, in songs: [Song]) {
        Task { await editor.move(fromOffsets: offsets, toOffset: destination, in: songs) { await model.load() } }
    }
}

/// Favorite songs.
struct MacFavorites: View {
    let library: Library
    @State private var model: LoadModel<SearchResult>

    init(library: Library) {
        self.library = library
        _model = State(initialValue: library.favoritesModel())
    }

    var body: some View {
        Group {
            if let result = model.value {
                MacSongTable(library: library, songs: result.songs)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Favorites")
        .task { await model.load() }
    }
}

/// Results for what's typed in the toolbar's search field.
struct MacSearchResults: View {
    let library: Library
    let query: String
    var books: MacBookContext?
    @State private var model: SearchModel
    @State private var foundBooks = false

    init(library: Library, query: String, books: MacBookContext? = nil) {
        self.library = library
        self.query = query
        self.books = books
        _model = State(initialValue: library.searchModel())
    }

    var body: some View {
        ScrollView {
            if let results = model.visibleResults {
                VStack(alignment: .leading, spacing: 12) {
                    if !results.albums.isEmpty {
                        Text("Albums").font(.title2.bold()).padding([.horizontal, .top], 24)
                        MacAlbumFlow(library: library, albums: results.albums)
                    }
                    if !results.songs.isEmpty {
                        Text("Songs").font(.title2.bold()).padding(.horizontal, 24)
                        MacSongTable(library: library, songs: results.songs)
                            .frame(height: CGFloat(min(results.songs.count, 12)) * 28 + 40)
                    }
                    if let books { MacBookSearchSection(context: books, query: query, hasResults: $foundBooks) }
                    if results.albums.isEmpty, results.songs.isEmpty, !foundBooks {
                        ContentUnavailableView.search(text: query)
                    }
                }
            } else if model.isSearching {
                ProgressView().padding(80)
            }
        }
        .navigationTitle("Search")
        .onAppear { model.updateQuery(query) }
        .onChange(of: query) { _, newQuery in model.updateQuery(newQuery) }
    }
}

/// A destination not rebuilt for the Mac yet.
struct MacComingSoon: View {
    let title: String
    let symbol: String

    var body: some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text("This screen is being rebuilt for the Mac."))
            .navigationTitle(title)
    }
}
