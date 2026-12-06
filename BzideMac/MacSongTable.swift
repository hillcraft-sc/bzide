import NavidromeCore
import SwiftUI

/// Songs in a table. Double-click plays from that song; right-click has the
/// actions. Albums, playlists, favorites and search all use it.
struct MacSongTable: View {
    let library: Library
    let songs: [Song]
    var showsTrackNumber = false
    @State private var selection: Set<String> = []

    var body: some View {
        Table(songs, selection: $selection) {
            TableColumn(showsTrackNumber ? "#" : "") { song in
                if library.engine.queue.current?.song.id == song.id {
                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(.tint)
                } else {
                    Text(showsTrackNumber ? (song.track.map(String.init) ?? "") : "")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .width(32)
            TableColumn("Title", value: \.title)
            TableColumn("Artist") { Text($0.artist ?? "").foregroundStyle(.secondary) }
            TableColumn("Album") { Text($0.album ?? "").foregroundStyle(.secondary) }
            TableColumn("Time") { song in
                Text(song.duration.map { Duration.seconds($0).formatted(.time(pattern: .minuteSecond)) } ?? "")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            .width(56)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            let chosen = songs.filter { ids.contains($0.id) }
            Button("Play", systemImage: "play.fill") { library.engine.play(songs: chosen) }
            Button("Play Next", systemImage: "text.insert") { library.engine.playNext(chosen) }
        } primaryAction: { ids in
            if let id = ids.first, let index = songs.firstIndex(where: { $0.id == id }) {
                library.engine.play(songs: songs, startIndex: index)
            }
        }
    }
}
