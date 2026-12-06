import NavidromeCore
import SwiftUI

/// A pushed genre page.
struct GenreRoute: Hashable { let name: String }

/// Genres in one list, filling the window; choosing one opens its albums.
struct MacGenres: View {
    let library: Library
    @State private var model: LoadModel<[Genre]>

    init(library: Library) {
        self.library = library
        _model = State(initialValue: library.genresModel())
    }

    var body: some View {
        Group {
            if let genres = model.value {
                List(genres) { genre in
                    NavigationLink(value: GenreRoute(name: genre.name)) {
                        HStack {
                            Text(genre.name)
                            Spacer()
                            if let count = genre.albumCount {
                                Text("\(count) albums").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            } else if case .failed(let message) = model.state {
                ContentUnavailableView("Couldn't Load Genres", systemImage: "exclamationmark.triangle", description: Text(message))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Genres")
        .navigationDestination(for: GenreRoute.self) { MacGenreAlbums(library: library, genre: $0.name) }
        .task { await model.load() }
    }
}

struct MacGenreAlbums: View {
    let library: Library
    let genre: String
    @State private var model: AlbumsModel

    init(library: Library, genre: String) {
        self.library = library
        self.genre = genre
        _model = State(initialValue: library.genreAlbumsModel(genre))
    }

    var body: some View {
        ScrollView {
            if let albums = model.albums {
                VStack(alignment: .leading, spacing: 0) {
                    Text(genre).font(.largeTitle.bold()).padding([.horizontal, .top], 24)
                    MacAlbumFlow(library: library, albums: albums) { await model.loadMoreIfNeeded(after: $0) }
                }
            } else {
                ProgressView().padding(80)
            }
        }
        .task { await model.load() }
    }
}

/// Albums played lately.
struct MacRecentlyPlayed: View {
    let library: Library
    @State private var model: LoadModel<[Album]>

    init(library: Library) {
        self.library = library
        _model = State(initialValue: library.recentlyPlayedModel())
    }

    var body: some View {
        ScrollView {
            if let albums = model.value {
                if albums.isEmpty {
                    ContentUnavailableView("Nothing Played Yet", systemImage: "clock", description: Text("Albums you play show up here."))
                } else {
                    MacAlbumFlow(library: library, albums: albums)
                }
            } else if case .failed(let message) = model.state {
                ContentUnavailableView("Couldn't Load", systemImage: "exclamationmark.triangle", description: Text(message))
            } else {
                ProgressView().padding(80)
            }
        }
        .navigationTitle("Recently Played")
        .task { await model.load() }
    }
}
