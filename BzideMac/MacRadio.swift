import NavidromeCore
import SwiftUI

/// Saved radio stations in a table. Double-click to listen.
struct MacRadio: View {
    let library: Library
    @State private var model: RadioStationsModel
    @State private var selection: String?
    @State private var filter = SavedStationsFilter()
    /// The filters and order, kept on this Mac.
    @AppStorage("savedStationsFilter") private var savedFilter = Data()
    @State private var editing: StationEditor.Target?
    @State private var deleting: RadioStation?
    @State private var errorMessage: String?
    @State private var isFinding = false

    init(library: Library) {
        self.library = library
        _model = State(initialValue: library.radioStationsModel())
    }

    private var allStations: [RadioStation] { model.stations + model.phoneStations }

    private var stations: [RadioStation] {
        filter.apply(allStations, countryName: Self.countryName)
    }

    private var hasBoth: Bool { !model.stations.isEmpty && !model.phoneStations.isEmpty }

    static func countryName(_ code: String) -> String {
        RadioBrowserClient.Country(code: code, stationCount: 0).name()
    }

    var body: some View {
        Group {
            if case .failed(let message) = model.state {
                ContentUnavailableView("Couldn't Load Stations", systemImage: "exclamationmark.triangle", description: Text(message))
            } else if case .loading = model.state {
                ProgressView()
            } else if allStations.isEmpty {
                ContentUnavailableView {
                    Label("No Radio Stations", systemImage: "dot.radiowaves.left.and.right")
                } description: {
                    Text("Find stations from around the world, or add one by its address.")
                } actions: {
                    Button("Find Stations…") { isFinding = true }.buttonStyle(.borderedProminent)
                    Button("Add Station…") { editing = .new }
                }
            } else {
                VStack(spacing: 0) {
                    filterBar
                    Divider()
                    if stations.isEmpty {
                        ContentUnavailableView(
                            "No Matching Stations", systemImage: "line.3.horizontal.decrease.circle",
                            description: Text(filter.hasFilters
                                ? "Country, genre and quality are known for stations added from Find Stations, or looked up while Find Stations Online is on."
                                : "No saved station has that name.")
                        )
                    } else {
                        table
                    }
                }
            }
        }
        .navigationTitle("Radio")
        .toolbar {
            ToolbarItem {
                Button("Find Stations", systemImage: "magnifyingglass") { isFinding = true }
                    .help("Search Radio Browser for stations to play and add")
            }
            ToolbarItem {
                Button("Add Station", systemImage: "plus") { editing = .new }
                    .help("Add a station by its address")
            }
            ToolbarItem {
                Button("Spin the Dial", systemImage: "dial.medium") { Task { await library.spinTheDialNow() } }
                    .disabled(library.spinTheDial.isSpinning || !library.settings.settings.findStationsOnline)
                    .help(library.settings.settings.findStationsOnline ? "Play a station picked for you" : "Turn on Find Stations Online in Settings first")
            }
        }
        .searchable(text: $filter.name, prompt: "Saved Stations")
        .onAppear {
            if let saved = try? JSONDecoder().decode(SavedStationsFilter.self, from: savedFilter) { filter = saved }
        }
        .onChange(of: filter) { savedFilter = (try? JSONEncoder().encode(filter)) ?? Data() }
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

    /// A visible way to search for stations, then the filters and order for the saved ones.
    private var filterBar: some View {
        HStack(spacing: 10) {
            Button("Find Stations…", systemImage: "magnifyingglass") { isFinding = true }
                .buttonStyle(.borderedProminent)
            Spacer()
            Menu(filter.countryCode.map(Self.countryName) ?? "Any Country") {
                Button("Any Country") { filter.countryCode = nil }
                Divider()
                ForEach(SavedStationsFilter.countries(in: allStations)) { country in
                    Button("\(country.name()) (\(country.stationCount))") { filter.countryCode = country.code }
                }
            }
            .fixedSize()
            Menu(filter.tag ?? "Any Genre") {
                Button("Any Genre") { filter.tag = nil }
                Divider()
                ForEach(SavedStationsFilter.tags(in: allStations)) { tag in
                    Button("\(tag.name) (\(tag.stationCount))") { filter.tag = tag.name }
                }
            }
            .fixedSize()
            Menu(filter.minimumBitrate.map { "\($0)+ kbps" } ?? "Any Quality") {
                Button("Any Quality") { filter.minimumBitrate = nil }
                ForEach(RadioBrowserClient.Query.bitrateChoices, id: \.self) { rate in
                    Button("\(rate) kbps or more") { filter.minimumBitrate = rate }
                }
            }
            .fixedSize()
            Picker("Sort", selection: $filter.sort) {
                ForEach(SavedStationsFilter.Sort.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden().fixedSize().help("Sort by")
            if filter.hasFilters { Button("Clear") { filter.clearFilters() } }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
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
            TableColumn("Saved In") { station in
                if hasBoth { Text(station.isOnPhone ? "This Mac" : "Server").foregroundStyle(.secondary) }
            }
            .width(80)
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
