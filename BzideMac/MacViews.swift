import NavidromeCore
import SwiftUI

struct MacRootView: View {
    let model: MacModel

    var body: some View {
        if let client = model.client, let engine = model.engine {
            MacLibraryView(model: model, client: client, engine: engine)
                .environment(\.artworkCache, model.artwork)
        } else {
            MacSignInView(model: model)
        }
    }
}

// MARK: - Sign in

struct MacSignInView: View {
    let model: MacModel
    @State private var serverURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var apiKey = ""
    @State private var useAPIKey = false

    private var canSignIn: Bool {
        guard !model.isSigningIn, !serverURL.isEmpty else { return false }
        return useAPIKey ? !apiKey.isEmpty : !username.isEmpty && !password.isEmpty
    }

    var body: some View {
        Form {
            Section("Navidrome server") {
                TextField("Address", text: $serverURL, prompt: Text("https://music.example.com"))
                Picker("Sign in with", selection: $useAPIKey) {
                    Text("Password").tag(false)
                    Text("API Key").tag(true)
                }
                .pickerStyle(.segmented)
                if useAPIKey {
                    SecureField("API Key", text: $apiKey)
                } else {
                    TextField("Username", text: $username)
                    SecureField("Password", text: $password)
                }
            }
            if let error = model.signInError {
                Text(error).foregroundStyle(.red)
            }
            Button("Sign In") {
                Task { await model.signIn(serverURL: serverURL, username: username, password: password, apiKey: useAPIKey ? apiKey : nil) }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!canSignIn)
        }
        .formStyle(.grouped)
        .frame(maxWidth: 460)
        .padding()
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
    let model: MacModel
    let client: SubsonicClient
    let engine: PlaybackEngine
    @State private var selection: LibrarySection? = .artists

    var body: some View {
        NavigationSplitView {
            List(LibrarySection.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.symbol).tag(section)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 200)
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
                            HStack(spacing: 10) {
                                MacArtworkView(coverArtID: artist.coverArtID, side: 32)
                                Text(artist.name)
                            }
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
                    HStack(spacing: 12) {
                        MacArtworkView(coverArtID: album.coverArtID, side: 40)
                        VStack(alignment: .leading) {
                            Text(album.name)
                            if let year = album.year { Text(String(year)).font(.caption).foregroundStyle(.secondary) }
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
                    HStack(spacing: 12) {
                        MacArtworkView(coverArtID: album.coverArtID, side: 40)
                        VStack(alignment: .leading) {
                            Text(album.name)
                            if let artist = album.artist { Text(artist).font(.caption).foregroundStyle(.secondary) }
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
            HStack(spacing: 16) {
                MacArtworkView(coverArtID: album.coverArtID, side: 140)
                VStack(alignment: .leading, spacing: 4) {
                    Text(album.name).font(.title2.bold())
                    if let artist = album.artist { Text(artist).foregroundStyle(.secondary) }
                    if let year = album.year { Text(String(year)).font(.caption).foregroundStyle(.secondary) }
                }
            }
            .padding(.vertical, 8)
            if let error { Text(error).foregroundStyle(.secondary) }
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                HStack {
                    Text(song.track.map(String.init) ?? "").foregroundStyle(.secondary).frame(width: 28, alignment: .trailing)
                    Text(song.title)
                    Spacer()
                    if let seconds = song.duration {
                        Text(Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))).foregroundStyle(.secondary)
                    }
                }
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
                MacArtworkView(coverArtID: song.coverArtID, side: 44)
                VStack(alignment: .leading) {
                    Text(song.title).lineLimit(1)
                    if let artist = song.artist { Text(artist).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                .frame(minWidth: 160, alignment: .leading)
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
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }
}
