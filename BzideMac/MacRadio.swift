import NavidromeCore
import SwiftUI

/// Saved radio stations in a table. Double-click to listen.
struct MacRadio: View {
    let library: Library
    @State private var model: RadioStationsModel
    @State private var selection: String?
    @State private var filter = ""
    @State private var editing: StationEditor.Target?
    @State private var deleting: RadioStation?
    @State private var errorMessage: String?
    @State private var isFinding = false

    init(library: Library) {
        self.library = library
        _model = State(initialValue: library.radioStationsModel())
    }

    private var stations: [RadioStation] {
        let all = model.stations + model.phoneStations
        guard !filter.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        Group {
            if case .failed(let message) = model.state {
                ContentUnavailableView("Couldn't Load Stations", systemImage: "exclamationmark.triangle", description: Text(message))
            } else if case .loading = model.state {
                ProgressView()
            } else if stations.isEmpty && filter.isEmpty {
                ContentUnavailableView("No Radio Stations", systemImage: "dot.radiowaves.left.and.right", description: Text("Add an internet radio station, or find one with the magnifying glass."))
            } else {
                table
            }
        }
        .navigationTitle("Radio")
        .toolbar {
            ToolbarItem {
                Button("Find Stations", systemImage: "magnifyingglass") { isFinding = true }
            }
            ToolbarItem {
                Button("Add Station", systemImage: "plus") { editing = .new }
            }
            ToolbarItem {
                Button("Spin the Dial", systemImage: "dial.medium") { Task { await library.spinTheDialNow() } }
                    .disabled(library.spinTheDial.isSpinning || !library.settings.settings.findStationsOnline)
                    .help(library.settings.settings.findStationsOnline ? "Play a station picked for you" : "Turn on Find Stations Online in Settings first")
            }
        }
        .searchable(text: $filter, prompt: "Filter Stations")
        .task(id: library.settings.settings.findStationsOnline) {
            // With Find Stations Online on, logos and details are looked up for saved stations.
            model.findsDetailsOnline = library.settings.settings.findStationsOnline
            await model.load()
            await model.findMissingDetails()
        }
        .sheet(isPresented: $isFinding) { MacFindStations(library: library, stations: model) }
        .sheet(item: $editing) { target in
            StationEditor(model: model, target: target).frame(width: 460, height: 420)
        }
        .confirmationDialog(
            "Delete \u{201C}\(deleting?.name ?? "")\u{201D}?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { station in
            Button("Delete Station", role: .destructive) { delete(station) }
        } message: { station in
            Text(station.isOnPhone ? "It's removed from this Mac." : "It's removed from the server, for every app that uses it.")
        }
        .alert("Couldn't Delete Station", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func delete(_ station: RadioStation) {
        Task {
            do throws(RadioStationsModel.ChangeError) { try await model.delete(station) } catch { errorMessage = error.message }
        }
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
                Button("Station Info", systemImage: "info.circle") {
                    library.info.open(.station(StationInfoSubject(station), playing: nil))
                }
                if let home = station.homePageURL {
                    Link("Open Homepage", destination: home)
                }
                if model.canChange(station) {
                    Divider()
                    Button("Edit…", systemImage: "pencil") { editing = .edit(station) }
                    Button("Delete…", systemImage: "trash", role: .destructive) { deleting = station }
                }
            }
        } primaryAction: { ids in
            if let station = stations.first(where: { ids.contains($0.id) }) {
                Task { await library.radio.start(station) }
            }
        }
    }
}
