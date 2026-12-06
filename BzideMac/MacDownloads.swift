import NavidromeCore
import SwiftUI

/// What's saved for offline listening: albums, playlists and single songs,
/// with the space they use. Double-click plays; right-click removes.
struct MacDownloads: View {
    let library: Library
    @State private var selection: String?
    @State private var isConfirmingRemoveAll = false

    private var downloads: DownloadManager { library.downloads }

    var body: some View {
        Group {
            if downloads.collections.isEmpty {
                ContentUnavailableView("No Downloads", systemImage: "arrow.down.circle", description: Text("Download an album or playlist to listen without a connection."))
            } else {
                Table(downloads.collections, selection: $selection) {
                    TableColumn("") { item in
                        MacCover(library: library, coverArtID: item.coverArtID, corner: 4)
                            .frame(width: 32, height: 32)
                    }
                    .width(44)
                    TableColumn("Name", value: \.name)
                    TableColumn("Artist") { Text($0.artist ?? "").foregroundStyle(.secondary) }
                    TableColumn("Kind") { Text(kindTitle($0.kind)).foregroundStyle(.secondary) }
                        .width(80)
                    TableColumn("Songs") { Text("\($0.songs.count)").monospacedDigit().foregroundStyle(.secondary) }
                        .width(56)
                }
                .contextMenu(forSelectionType: String.self) { ids in
                    let chosen = downloads.collections.filter { ids.contains($0.id) }
                    Button("Play", systemImage: "play.fill") { play(chosen) }
                    Button("Remove Download", systemImage: "trash", role: .destructive) {
                        for item in chosen { downloads.remove(collectionID: item.id) }
                    }
                } primaryAction: { ids in
                    play(downloads.collections.filter { ids.contains($0.id) })
                }
            }
        }
        .navigationTitle("Downloads")
        .toolbar {
            ToolbarItem {
                Text(ByteCountFormatter.string(fromByteCount: downloads.totalBytes, countStyle: .file))
                    .foregroundStyle(.secondary)
            }
            ToolbarItem {
                Button("Remove All", systemImage: "trash") { isConfirmingRemoveAll = true }
                    .disabled(downloads.collections.isEmpty)
            }
        }
        .confirmationDialog("Remove all downloads?", isPresented: $isConfirmingRemoveAll) {
            Button("Remove All", role: .destructive) { downloads.removeAll() }
        } message: {
            Text("Downloaded songs are deleted from this Mac. Your server's music isn't touched.")
        }
    }

    private func kindTitle(_ kind: DownloadCollection.Kind) -> String {
        switch kind {
        case .album: "Album"
        case .playlist: "Playlist"
        case .song: "Song"
        }
    }

    private func play(_ items: [DownloadCollection]) {
        let songs = items.flatMap(\.songs)
        guard !songs.isEmpty else { return }
        library.engine.play(songs: songs)
    }
}
