import NavidromeCore
import SwiftUI

/// Find Stations: Radio Browser's directory, searchable and filterable. Play
/// a station, or add it to your stations (the server for an admin, else this Mac).
struct MacFindStations: View {
    let library: Library
    let stations: RadioStationsModel
    @State private var model: StationSearchModel
    @State private var addingID: String?
    @State private var refused: (station: RadioBrowserStation, reason: String)?
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    init(library: Library, stations: RadioStationsModel) {
        self.library = library
        self.stations = stations
        let search = library.stationSearchModel()
        #if DEBUG
        if ScreenshotScript.screen == .findStations { search.query.tag = ScreenshotScript.stationGenre }
        #endif
        _model = State(initialValue: search)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                TextField("Station Name", text: $model.query.name).textFieldStyle(.roundedBorder)
                countryMenu
                genreMenu
                Menu(model.query.minimumBitrate.map { "\($0)+ kbps" } ?? "Any Quality") {
                    Button("Any Quality") { model.query.minimumBitrate = nil }
                    ForEach(RadioBrowserClient.Query.bitrateChoices, id: \.self) { rate in
                        Button("\(rate) kbps or more") { model.query.minimumBitrate = rate }
                    }
                }
                .fixedSize()
                Picker("Order", selection: $model.query.order) {
                    ForEach(RadioBrowserClient.Order.sortable, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
            }
            .padding(12)
            Divider()
            results
            Divider()
            HStack {
                Text("From Radio Browser (radio-browser.info)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 760, height: 600)
        .task(id: model.query) { await model.update() }
        .alert("Couldn't Add to Server", isPresented: Binding(get: { refused != nil }, set: { if !$0 { refused = nil } })) {
            Button("Add to This Mac") { if let refused { add(refused.station, to: .phone) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(refused?.reason ?? "")\n\nAdd it to this Mac instead?")
        }
        .alert("Couldn't Add Station", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var countryMenu: some View {
        Menu(model.query.countryCode.map { RadioBrowserClient.Country(code: $0, stationCount: 0).name() } ?? "Any Country") {
            Button("Any Country") { model.query.countryCode = nil }
            if case .loaded(let countries) = model.countries {
                Divider()
                ForEach(countries) { country in
                    Button(country.name()) { model.query.countryCode = country.code }
                }
            }
        }
        .fixedSize()
        .task { await model.loadCountries() }
    }

    private var genreMenu: some View {
        Menu(model.query.tag ?? "Any Genre") {
            Button("Any Genre") { model.query.tag = nil }
            if case .loaded(let tags) = model.tags {
                Divider()
                ForEach(tags) { tag in
                    Button(tag.name) { model.query.tag = tag.name }
                }
            }
        }
        .fixedSize()
        .task { await model.loadTags() }
    }

    @ViewBuilder private var results: some View {
        LoadStateView(state: model.state, retry: model.update) { found in
            if found.isEmpty {
                ContentUnavailableView.search(text: model.query.name)
            } else {
                List {
                    ForEach(found) { station in
                        row(station)
                            .task { if station.id == found.last?.id { await model.loadMore() } }
                    }
                }
                .listStyle(.inset)
            }
        }
    }

    private func row(_ station: RadioBrowserStation) -> some View {
        let isAdded = stations.contains(stream: station.streamURL)
        return HStack(spacing: 12) {
            MacCover(library: library, coverArtID: station.radioStation.coverArtID, corner: 4, placeholder: "dot.radiowaves.left.and.right")
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(station.name).lineLimit(1)
                if !station.summary.isEmpty { Text(station.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            if library.radio.startingStationID == station.radioStation.id { ProgressView().controlSize(.small) }
            Button("Play", systemImage: "play.fill") { play(station) }.labelStyle(.iconOnly).buttonStyle(.borderless)
            if addingID == station.id {
                ProgressView().controlSize(.small)
            } else if isAdded {
                Image(systemName: "checkmark").foregroundStyle(.secondary).help("In your stations")
            } else {
                Button(stations.newStationPlace == .server ? "Add to Server" : "Add to My Stations", systemImage: "plus.circle") { add(station) }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
        }
        .contentShape(.rect)
        .onTapGesture(count: 2) { play(station) }
        .contextMenu {
            Button("Play", systemImage: "play.fill") { play(station) }
            if !isAdded { Button("Add to My Stations", systemImage: "plus") { add(station) } }
            if let home = station.homePageURL { Link("Open Homepage", destination: home) }
        }
    }

    private func play(_ station: RadioBrowserStation) {
        model.played(station)
        Task { await library.radio.start(station.radioStation) }
    }

    private func add(_ station: RadioBrowserStation, to place: RadioStationsModel.Place? = nil) {
        addingID = station.id
        let place = place ?? stations.newStationPlace
        Task {
            defer { addingID = nil }
            do throws(RadioStationsModel.ChangeError) {
                try await stations.add(station.draft, details: StationDetails(station), to: place)
            } catch {
                if case .server(let reason) = error, place == .server { refused = (station, reason) } else { errorMessage = error.message }
            }
        }
    }
}
