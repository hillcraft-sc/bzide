import NavidromeCore
import SwiftUI

/// Saved radio stations in a table. Double-click to listen.
struct MacRadio: View {
    let library: Library
    @State private var model: RadioStationsModel
    @State private var selection: String?
    @State private var filter = ""

    init(library: Library) {
        self.library = library
        _model = State(initialValue: library.radioStationsModel())
    }

    private var stations: [RadioStation] {
        let all = model.stations
        guard !filter.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        Group {
            if case .failed(let message) = model.state {
                ContentUnavailableView("Couldn't Load Stations", systemImage: "exclamationmark.triangle", description: Text(message))
            } else if case .loading = model.state {
                ProgressView()
            } else if model.stations.isEmpty {
                ContentUnavailableView("No Stations", systemImage: "dot.radiowaves.left.and.right", description: Text("Stations saved on your server appear here."))
            } else {
                table
            }
        }
        .navigationTitle("Radio")
        .toolbar {
            ToolbarItem {
                Button("Spin the Dial", systemImage: "dial.medium") { Task { await library.spinTheDialNow() } }
                    .disabled(library.spinTheDial.isSpinning || !library.settings.settings.findStationsOnline)
                    .help(library.settings.settings.findStationsOnline ? "Play a station picked for you" : "Turn on Find Stations Online in Settings first")
            }
        }
        .searchable(text: $filter, prompt: "Filter Stations")
        .task { await model.load() }
    }

    private var table: some View {
        Table(stations, selection: $selection) {
            TableColumn("") { station in
                MacCover(library: library, coverArtID: station.coverArtID, corner: 4, placeholder: "dot.radiowaves.left.and.right")
                    .frame(width: 28, height: 28)
            }
            .width(40)
            TableColumn("Station") { station in
                HStack {
                    if library.engine.queue.current?.song.id == station.songID {
                        Image(systemName: "speaker.wave.2.fill").foregroundStyle(.tint)
                    }
                    Text(station.name)
                    if library.radio.startingStationID == station.id { ProgressView().controlSize(.small) }
                }
            }
            TableColumn("Details") { station in
                Text(station.details?.summary ?? station.streamURL.host() ?? "").foregroundStyle(.secondary)
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let station = stations.first(where: { ids.contains($0.id) }) {
                Button("Play", systemImage: "play.fill") { Task { await library.radio.start(station) } }
                if let home = station.homePageURL {
                    Link("Open Homepage", destination: home)
                }
            }
        } primaryAction: { ids in
            if let station = stations.first(where: { ids.contains($0.id) }) {
                Task { await library.radio.start(station) }
            }
        }
    }
}
