import NavidromeCore
import SwiftUI

/// Genres: the list on the left, the chosen genre's albums on the right.
struct MacGenres: View {
    let library: Library
    @State private var model: LoadModel<[Genre]>
    @State private var selection: String?

    init(library: Library) {
        self.library = library
        _model = State(initialValue: library.genresModel())
    }

    var body: some View {
        HSplitView {
            List(model.value ?? [], selection: $selection) { genre in
                HStack {
                    Text(genre.name)
                    Spacer()
                    if let count = genre.albumCount { Text("\(count)").foregroundStyle(.secondary).monospacedDigit() }
                }
                .tag(genre.id)
            }
            .listStyle(.inset)
            .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)
            Group {
                if let selection {
                    MacGenreAlbums(library: library, genre: selection).id(selection)
                } else {
                    ContentUnavailableView("Select a Genre", systemImage: "guitars")
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity)
        }
        .navigationTitle("Genres")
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
