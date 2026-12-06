import NavidromeCore
import SwiftUI

/// All albums as a grid of covers with a sort menu.
struct MacAlbumGrid: View {
    let library: Library
    @State private var model: AlbumsModel
    @State private var sort: AlbumSort

    init(library: Library, sort: AlbumSort = .newest) {
        self.library = library
        _sort = State(initialValue: sort)
        _model = State(initialValue: library.albumsModel(sort: sort))
    }

    var body: some View {
        ScrollView {
            if let albums = model.albums {
                MacAlbumFlow(library: library, albums: albums) { await model.loadMoreIfNeeded(after: $0) }
            } else if case .failed(let message) = model.state {
                ContentUnavailableView("Couldn't Load Albums", systemImage: "exclamationmark.triangle", description: Text(message))
            } else {
                ProgressView().padding(80)
            }
        }
        .navigationTitle("Albums")
        .toolbar {
            ToolbarItem {
                Picker("Sort", selection: $sort) {
                    ForEach(AlbumSort.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }
        .onChange(of: sort) { _, newSort in Task { await model.setSort(newSort) } }
        .task { await model.load() }
    }
}

/// A grid of album covers that open their page.
struct MacAlbumFlow: View {
    let library: Library
    let albums: [Album]
    var onAppear: (Album) async -> Void = { _ in }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 210), spacing: 22, alignment: .top)], spacing: 26) {
            ForEach(albums) { album in
                NavigationLink(value: album.id) { MacAlbumCell(library: library, album: album) }
                    .buttonStyle(.plain)
                    .task { await onAppear(album) }
            }
        }
        .padding(24)
    }
}

struct MacAlbumCell: View {
    let library: Library
    let album: Album

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            MacCover(library: library, coverArtID: album.coverArtID, corner: 6)
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            Text(album.name).lineLimit(1).padding(.top, 4)
            Text(album.artist ?? "").font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
        .contentShape(.rect)
        .contextMenu {
            Button("Play", systemImage: "play.fill") { play(shuffled: false) }
            Button("Shuffle", systemImage: "shuffle") { play(shuffled: true) }
        }
    }

    private func play(shuffled: Bool) {
        Task {
            guard let full = await library.fullAlbum(id: album.id), !full.songs.isEmpty else { return }
            if shuffled { library.engine.playShuffled(full.songs) } else { library.engine.play(songs: full.songs) }
        }
    }
}

/// One album: a header, then its songs in a table.
struct MacAlbumPage: View {
    let library: Library
    @State private var model: LoadModel<Album>

    init(library: Library, albumID: String) {
        self.library = library
        _model = State(initialValue: library.albumModel(id: albumID))
    }

    var body: some View {
        Group {
            if let album = model.value {
                VStack(spacing: 0) {
                    header(album)
                    Divider()
                    MacSongTable(library: library, songs: album.songs, showsTrackNumber: true)
                }
                .navigationTitle(album.name)
            } else if case .failed(let message) = model.state {
                ContentUnavailableView("Couldn't Load Album", systemImage: "exclamationmark.triangle", description: Text(message))
            } else {
                ProgressView()
            }
        }
        .task { await model.load() }
    }

    private func header(_ album: Album) -> some View {
        HStack(alignment: .bottom, spacing: 24) {
            MacCover(library: library, coverArtID: album.coverArtID, corner: 8)
                .frame(width: 200, height: 200)
                .shadow(radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 4) {
                Text(album.name).font(.title.bold()).lineLimit(2)
                Text(album.artist ?? "").font(.title3).foregroundStyle(.tint)
                Text([album.genre, album.year.map(String.init), album.songCount.map { "\($0) songs" }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Play", systemImage: "play.fill") { library.engine.play(songs: album.songs) }
                    Button("Shuffle", systemImage: "shuffle") { library.engine.playShuffled(album.songs) }
                }
                .controlSize(.large)
                .padding(.top, 10)
            }
            Spacer()
        }
        .padding(24)
    }
}
