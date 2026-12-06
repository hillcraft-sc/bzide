import NavidromeCore
import SwiftUI

/// What to show for what's connected, as on the iPhone (`ContentView`): asking
/// what to connect, the music library, or the audiobook-only app.
struct MacRootView: View {
    let model: AppModel

    var body: some View {
        switch AppEntry.screen(hasMusicServer: model.library != nil, hasBookServer: model.audiobooks.isConnected) {
        case .music:
            if let library = model.library, let client = model.client {
                MacLibraryView(model: model, library: library, client: client)
                    .environment(\.macLibrary, library)
            }
        case .booksOnly:
            BookOnlyRootView(model: model)
        case .welcome:
            WelcomeView(model: model)
        }
    }
}

extension EnvironmentValues {
    /// For the covers, which load through the library's artwork cache.
    @Entry var macLibrary: Library?
}

/// A square cover, or a music note while it loads or when there isn't one.
/// Decorative: the row it sits in says what it is.
struct MacArtworkView: View {
    let coverArtID: String?
    let side: CGFloat
    @Environment(\.macLibrary) private var library
    @Environment(\.displayScale) private var scale
    @State private var image: PlatformImage?

    var body: some View {
        ZStack {
            if let image {
                Image(platformImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
                Image(systemName: "music.note").foregroundStyle(.secondary).font(.system(size: side * 0.4))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side > 100 ? 8 : 4))
        .accessibilityHidden(true)
        .task(id: coverArtID) {
            image = nil
            guard let coverArtID, let library else { return }
            image = await library.artwork.image(for: coverArtID, pixels: Int(side * scale))
        }
    }
}

// MARK: - Library

private enum LibrarySection: String, CaseIterable, Identifiable, Hashable {
    case artists = "Artists"
    case newest = "Newest"
    case recent = "Recently Played"
    case random = "Random"
    case starred = "Favorites"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .artists: "music.microphone"
        case .newest: "sparkles"
        case .recent: "clock"
        case .random: "dice"
        case .starred: "heart"
        }
    }
    var listType: AlbumListType? {
        switch self {
        case .artists: nil
        case .newest: .newest
        case .recent: .recent
        case .random: .random
        case .starred: .starred
        }
    }
}

struct MacLibraryView: View {
    let model: AppModel
    let library: Library
    let client: SubsonicClient
    private var engine: PlaybackEngine { library.engine }
    @State private var selection: LibrarySection? = .artists

    var body: some View {
        NavigationSplitView {
            List(LibrarySection.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.symbol).font(.title3).padding(.vertical, 4).tag(section)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
            .safeAreaInset(edge: .bottom) {
                Button("Sign Out", role: .destructive) { model.signOut() }
                    .buttonStyle(.link).padding(8)
            }
        } detail: {
            NavigationStack {
                if let selection {
                    if let type = selection.listType {
                        MacAlbumGrid(title: selection.rawValue, client: client, engine: engine, type: type)
                    } else {
                        MacArtistList(client: client, engine: engine)
                    }
                }
            }
            .id(selection)
        }
        .safeAreaInset(edge: .bottom) { MacPlayerBar(engine: engine) }
        // The space bar plays and pauses wherever focus is in the library. A
        // menu shortcut with no modifier loses to the list that has focus, which
        // uses space itself, so it's handled here as the key travels up.
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.space) {
            engine.togglePlayPause()
            return .handled
        }
    }
}

struct MacArtistList: View {
    let client: SubsonicClient
    let engine: PlaybackEngine
    @State private var sections: [ArtistSection] = []
    @State private var error: String?

    var body: some View {
        List {
            if let error { Text(error).foregroundStyle(.secondary) }
            ForEach(sections, id: \.name) { section in
                Section(section.name) {
                    ForEach(section.artists) { artist in
                        NavigationLink {
                            MacArtistView(client: client, engine: engine, artist: artist)
                        } label: {
                            HStack(spacing: 14) {
                                MacArtworkView(coverArtID: artist.coverArtID, side: 56)
                                Text(artist.name).font(.title3)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
        .navigationTitle("Artists")
        .task {
            do { sections = try await client.artists() } catch { self.error = error.localizedDescription }
        }
    }
}

struct MacArtistView: View {
    let client: SubsonicClient
    let engine: PlaybackEngine
    let artist: Artist
    @State private var albums: [Album] = []
    @State private var error: String?

    var body: some View {
        List {
            if let error { Text(error).foregroundStyle(.secondary) }
            ForEach(albums) { album in
                NavigationLink {
                    MacAlbumView(client: client, engine: engine, album: album)
                } label: {
                    HStack(spacing: 16) {
                        MacArtworkView(coverArtID: album.coverArtID, side: 72)
                        VStack(alignment: .leading) {
                            Text(album.name).font(.title3)
                            if let year = album.year { Text(String(year)).font(.body).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .navigationTitle(artist.name)
        .task {
            do { albums = try await client.artist(id: artist.id).albums } catch { self.error = error.localizedDescription }
        }
    }
}

struct MacAlbumGrid: View {
    let title: String
    let client: SubsonicClient
    let engine: PlaybackEngine
    let type: AlbumListType
    @State private var albums: [Album] = []
    @State private var error: String?

    var body: some View {
        List {
            if let error { Text(error).foregroundStyle(.secondary) }
            ForEach(albums) { album in
                NavigationLink {
                    MacAlbumView(client: client, engine: engine, album: album)
                } label: {
                    HStack(spacing: 16) {
                        MacArtworkView(coverArtID: album.coverArtID, side: 72)
                        VStack(alignment: .leading) {
                            Text(album.name).font(.title3)
                            if let artist = album.artist { Text(artist).font(.body).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .task {
            do { albums = try await client.albumList(type, size: 60) } catch { self.error = error.localizedDescription }
        }
    }
}

struct MacAlbumView: View {
    let client: SubsonicClient
    let engine: PlaybackEngine
    let album: Album
    @State private var songs: [Song] = []
    @State private var error: String?

    var body: some View {
        List {
            HStack(spacing: 24) {
                MacArtworkView(coverArtID: album.coverArtID, side: 220)
                VStack(alignment: .leading, spacing: 4) {
                    Text(album.name).font(.largeTitle.bold())
                    if let artist = album.artist { Text(artist).font(.title2).foregroundStyle(.secondary) }
                    if let year = album.year { Text(String(year)).font(.title3).foregroundStyle(.secondary) }
                }
            }
            .padding(.vertical, 12)
            if let error { Text(error).foregroundStyle(.secondary) }
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                HStack {
                    Text(song.track.map(String.init) ?? "").foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                    Text(song.title)
                    Spacer()
                    if let seconds = song.duration {
                        Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))).foregroundStyle(.secondary)
                    }
                }
                .font(.title3)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                // Double-click plays the album from this song.
                .onTapGesture(count: 2) { engine.play(songs: songs, startIndex: index) }
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(named: "Play") { engine.play(songs: songs, startIndex: index) }
            }
        }
        .navigationTitle(album.name)
        .toolbar {
            ToolbarItem {
                Button("Play", systemImage: "play.fill") { engine.play(songs: songs) }.disabled(songs.isEmpty)
            }
            ToolbarItem {
                Button("Shuffle", systemImage: "shuffle") { engine.playShuffled(songs) }.disabled(songs.isEmpty)
            }
        }
        .task {
            do { songs = try await client.album(id: album.id).songs } catch { self.error = error.localizedDescription }
        }
    }
}

// MARK: - Player bar

struct MacPlayerBar: View {
    let engine: PlaybackEngine

    var body: some View {
        if let song = engine.queue.current?.song {
            HStack(spacing: 16) {
                MacArtworkView(coverArtID: song.coverArtID, side: 72)
                VStack(alignment: .leading) {
                    Text(song.title).font(.title3.bold()).lineLimit(1)
                    if let artist = song.artist { Text(artist).font(.body).foregroundStyle(.secondary).lineLimit(1) }
                }
                .frame(minWidth: 220, alignment: .leading)
                Button("Previous", systemImage: "backward.fill") { engine.previous() }
                Button(engine.status == .playing ? "Pause" : "Play", systemImage: engine.status == .playing ? "pause.fill" : "play.fill") {
                    engine.togglePlayPause()
                }
                Button("Next", systemImage: "forward.fill") { engine.next() }
                if let duration = engine.duration, duration > 0 {
                    Slider(value: Binding(get: { min(engine.position, duration) }, set: { engine.seek(to: $0) }), in: 0...duration)
                        .accessibilityLabel("Position")
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(.title)
            .controlSize(.large)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
    }
}
