import NavidromeCore
import SwiftUI

/// Jumps to an album or artist page from anywhere in the window.
struct MacNavigator {
    var album: (String) -> Void
    var artist: (String) -> Void
}

extension EnvironmentValues {
    @Entry var macNavigator: MacNavigator?
}

/// The right-click menu for songs: play, queue, favorite, rate, playlists,
/// download and info. Used by every table and list of songs.
struct MacSongMenu: View {
    let library: Library
    let songs: [Song]

    @Environment(\.macNavigator) private var navigator

    private var single: Song? { songs.count == 1 ? songs.first : nil }

    var body: some View {
        Button("Play", systemImage: "play.fill") { library.engine.play(songs: songs) }
        Button("Play Next", systemImage: "text.insert") { library.engine.playNext(songs) }
        Button("Add to Queue", systemImage: "text.append") { library.engine.append(songs) }
        Divider()
        Button("Add to Playlist…", systemImage: "music.note.list") { library.addToPlaylist.open(songs) }
        if let song = single {
            favorite(song)
            rating(song)
        }
        Divider()
        download
        if let song = single {
            Button("Song Info", systemImage: "info.circle") { library.info.open(.song(song)) }
            if let navigator {
                Divider()
                if let albumID = song.albumID {
                    Button("Go to Album", systemImage: "square.stack") { navigator.album(albumID) }
                }
                if let artistID = song.artistID {
                    Button("Go to Artist", systemImage: "music.mic") { navigator.artist(artistID) }
                }
            }
        }
    }

    @ViewBuilder private func favorite(_ song: Song) -> some View {
        let isFavorite = library.stars.isStarred(.song(id: song.id), fromServer: song.isStarred)
        Button(isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: isFavorite ? "heart.slash" : "heart") {
            Task { await library.stars.toggle(.song(id: song.id), fromServer: song.isStarred) }
        }
    }

    @ViewBuilder private func rating(_ song: Song) -> some View {
        let target = StarTarget.song(id: song.id)
        Menu("Rate", systemImage: "star") {
            if library.settings.settings.useSimplifiedRating {
                ForEach(Rating.allCases, id: \.self) { rating in
                    Button(rating.title) { Task { await library.ratings.choose(rating, for: target, fromServer: song.userRating) } }
                }
            } else {
                ForEach(1...5, id: \.self) { count in
                    Button(String(repeating: "★", count: count)) {
                        Task { await library.ratings.choose(stars: count, for: target, fromServer: song.userRating) }
                    }
                }
            }
            Divider()
            Button("Clear Rating") { Task { await library.ratings.clear(target, fromServer: song.userRating) } }
        }
    }

    @ViewBuilder private var download: some View {
        if let song = single, let stored = library.downloads.collection(id: DownloadCollection.id(.song, serverID: song.id)) {
            Button("Remove Download", systemImage: "trash") { library.downloads.remove(collectionID: stored.id) }
        } else {
            Button("Download", systemImage: "arrow.down.circle") {
                Task { await library.quickActions.perform(.download, on: .songs(songs)) }
            }
        }
    }
}

/// The right-click menu for an album, which may not be loaded: its songs are
/// fetched when an action needs them.
struct MacAlbumMenu: View {
    let library: Library
    let album: Album

    var body: some View {
        Button("Play", systemImage: "play.fill") { run(.play) }
        Button("Shuffle", systemImage: "shuffle") { run(.shuffle) }
        Button("Play Next", systemImage: "text.insert") { run(.playNext) }
        Button("Add to Queue", systemImage: "text.append") { run(.addToQueue) }
        Divider()
        Button("Add to Playlist…", systemImage: "music.note.list") { run(.addToPlaylist) }
        let isFavorite = library.stars.isStarred(.album(id: album.id), fromServer: album.isStarred)
        Button(isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: isFavorite ? "heart.slash" : "heart") {
            Task { await library.stars.toggle(.album(id: album.id), fromServer: album.isStarred) }
        }
        Divider()
        if let stored = library.downloads.collection(id: DownloadCollection.id(.album, serverID: album.id)) {
            Button("Remove Download", systemImage: "trash") { library.downloads.remove(collectionID: stored.id) }
        } else {
            Button("Download", systemImage: "arrow.down.circle") { run(.download) }
        }
    }

    private func run(_ action: QuickActions.Action) {
        Task { await library.quickActions.perform(action, on: .album(id: album.id)) }
    }
}

// MARK: - Sheets

/// Choosing a playlist for songs, or making a new one.
struct MacAddToPlaylistSheet: View {
    let library: Library
    let pending: AddToPlaylistRequest.Pending
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var isNaming = false

    private var editor: PlaylistEditor { library.playlistEditor }

    var body: some View {
        VStack(spacing: 0) {
            Text(pending.title).font(.headline).padding()
            Divider()
            List {
                Button("New Playlist…", systemImage: "plus") { newName = ""; isNaming = true }
                switch editor.playlists {
                case .loading: ProgressView()
                case .failed(let message): Text(message).foregroundStyle(.secondary)
                case .loaded(let playlists):
                    ForEach(playlists) { playlist in
                        Button {
                            Task { if await editor.add(pending.songs, to: playlist) { dismiss() } }
                        } label: {
                            Label(playlist.name.isEmpty ? "Untitled" : playlist.name, systemImage: "music.note.list")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .disabled(editor.isSaving)
            Divider()
            HStack {
                if let error = editor.error { Text(error).foregroundStyle(.red).font(.caption) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 380, height: 420)
        .alert("New Playlist", isPresented: $isNaming) {
            TextField("Name", text: $newName)
            Button("Create") { Task { if await editor.create(named: newName, with: pending.songs) { dismiss() } } }
                .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .task { await editor.loadPlaylists() }
    }
}

/// A song's details.
struct MacSongInfo: View {
    let song: Song
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Form {
                row("Title", song.title)
                row("Artist", song.artist)
                row("Album Artist", song.details.albumArtist)
                row("Album", song.album)
                row("Composer", song.details.composer)
                row("Year", song.year.map(String.init))
                row("Genre", song.details.genres.isEmpty ? song.genre : song.details.genres.joined(separator: ", "))
                row("Track", song.track.map(String.init))
                row("Time", song.duration.map { Duration.seconds($0).formatted(.time(pattern: .minuteSecond)) })
                row("Format", [song.suffix?.uppercased(), song.bitRate.map { "\($0) kbps" }].compactMap { $0 }.joined(separator: " · "))
                row("Sample Rate", song.details.sampleRate.map { "\($0) Hz" })
                row("Bit Depth", song.details.bitDepth.map { "\($0) bit" })
                row("Size", song.details.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) })
                row("Plays", song.details.playCount.map(String.init))
                row("Last Played", song.details.lastPlayed?.formatted(date: .abbreviated, time: .shortened))
                row("Added", song.details.added?.formatted(date: .abbreviated, time: .omitted))
                row("Comment", song.details.comment)
            }
            .formStyle(.grouped)
        .macThemedContent()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 460, height: 520)
    }

    @ViewBuilder private func row(_ title: String, _ value: String?) -> some View {
        if let value, !value.isEmpty { LabeledContent(title, value: value) }
    }
}
