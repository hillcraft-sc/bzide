import NavidromeCore
import SwiftUI

/// Spin the Dial's genres: Radio Browser's most common ones, any number
/// ticked; none ticked means any genre.
struct MacDialGenres: View {
    @State private var model: StationSearchModel
    @Binding var genres: [String]
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    init(model: StationSearchModel, genres: Binding<[String]>) {
        _model = State(initialValue: model)
        _genres = genres
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Spin the Dial Genres").font(.headline)
                Spacer()
                Button("Any Genre") { genres = [] }.disabled(genres.isEmpty)
            }
            .padding(12)
            TextField("Search Genres", text: $search).textFieldStyle(.roundedBorder).padding([.horizontal, .bottom], 12)
            LoadStateView(state: model.tags, retry: model.loadTags) { tags in
                let shown = search.isEmpty ? tags : tags.filter { $0.name.localizedStandardContains(search) }
                List(shown) { tag in
                    Toggle(isOn: Binding(get: { genres.contains(tag.name) }, set: { on in
                        if on { genres.append(tag.name) } else { genres.removeAll { $0 == tag.name } }
                    })) {
                        HStack {
                            Text(tag.name)
                            Spacer()
                            Text(tag.stationCount.formatted()).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
                .overlay { if shown.isEmpty && !search.isEmpty { ContentUnavailableView.search(text: search) } }
            }
            Divider()
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }.padding(12)
        }
        .frame(width: 380, height: 520)
        .task { await model.loadTags() }
    }
}

/// Weather (Live)'s Place field: looked up when Return is pressed or the field
/// is left, with what Apple matched shown under it.
struct MacWeatherPlaceField: View {
    @Bindable var settings: StreamingSettingsModel
    @FocusState private var isEditing: Bool
    @State private var isLooking = false
    @State private var noMatch = false

    private var typed: String { settings.settings.liveWeatherCity }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Place", text: $settings.settings.liveWeatherCity, prompt: Text("City and state, or ZIP code"))
                .focused($isEditing)
                .onSubmit(lookUp)
                .onChange(of: isEditing) { _, editing in if !editing { lookUp() } }
                .onChange(of: typed) { noMatch = false }
            if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private var status: String? {
        if typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        if isLooking { return "Looking up…" }
        if noMatch { return "No match. Try adding the state or country, or a ZIP code." }
        if let match = settings.settings.liveWeatherPlace, match.matches(typed) { return "Found: \(match.name)" }
        return nil
    }

    private func lookUp() {
        let query = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            settings.settings.liveWeatherPlace = nil
            return
        }
        if let match = settings.settings.liveWeatherPlace, match.matches(query) { return }
        isLooking = true
        Task {
            let match = await LiveWeatherSource.lookUp(query)
            isLooking = false
            guard settings.settings.liveWeatherCity.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
            settings.settings.liveWeatherPlace = match
            noMatch = match == nil
        }
    }
}
