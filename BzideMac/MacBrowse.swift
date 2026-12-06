import NavidromeCore
import SwiftUI

/// Artists: the list on the left, the chosen artist's albums on the right.
struct MacArtists: View {
    let library: Library
    @State private var model: LoadModel<[ArtistSection]>
    @State private var selection: String?

    init(library: Library) {
        self.library = library
        _model = State(initialValue: library.artistsModel())
    }

    var body: some View {
        HSplitView {
            List(selection: $selection) {
                ForEach(model.value ?? [], id: \.name) { section in
                    Section(section.name) {
                        ForEach(section.artists) { artist in
                            Label {
                                Text(artist.name)
                            } icon: {
                                MacCover(library: library, coverArtID: artist.coverArtID, corner: 14, placeholder: "person.fill")
                                    .frame(width: 28, height: 28)
                            }
                            .tag(artist.id)
                        }
                    }
                }
            }
            .listStyle(.inset)
            .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)
            Group {
                if let selection {
                    MacArtistPage(library: library, artistID: selection).id(selection)
                } else {
                    ContentUnavailableView("Select an Artist", systemImage: "music.microphone")
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity)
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

/// Playlists on the left, the chosen playlist's songs on the right.
struct MacPlaylists: View {
    let library: Library
    let initialSelection: String?
    @State private var model: LoadModel<[Playlist]>
    @State private var selection: String?

    init(library: Library, selection: String? = nil) {
        self.library = library
        initialSelection = selection
        _selection = State(initialValue: selection)
        _model = State(initialValue: library.playlistsModel())
    }

    var body: some View {
        HSplitView {
            List(model.value ?? [], selection: $selection) { playlist in
                Label(playlist.name, systemImage: "music.note.list").tag(playlist.id)
            }
            .listStyle(.inset)
            .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)
            Group {
                if let selection {
                    MacPlaylistPage(library: library, playlistID: selection).id(selection)
                } else {
                    ContentUnavailableView("Select a Playlist", systemImage: "music.note.list")
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity)
        }
        .navigationTitle("Playlists")
        .task { await model.load() }
    }
}

struct MacPlaylistPage: View {
    let library: Library
    @State private var model: LoadModel<Playlist>

    init(library: Library, playlistID: String) {
        self.library = library
        _model = State(initialValue: library.playlistModel(id: playlistID))
    }

    var body: some View {
        Group {
            if let playlist = model.value {
                VStack(spacing: 0) {
                    HStack {
                        Text(playlist.name).font(.title.bold())
                        Spacer()
                        Button("Play", systemImage: "play.fill") { library.engine.play(songs: playlist.songs) }
                        Button("Shuffle", systemImage: "shuffle") { library.engine.playShuffled(playlist.songs) }
                    }
                    .controlSize(.large)
                    .padding(20)
                    Divider()
                    MacSongTable(library: library, songs: playlist.songs)
                }
            } else {
                ProgressView()
            }
        }
        .task { await model.load() }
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
    @State private var model: SearchModel

    init(library: Library, query: String) {
        self.library = library
        self.query = query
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
                    if results.albums.isEmpty, results.songs.isEmpty {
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
