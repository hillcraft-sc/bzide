import NavidromeCore
import SwiftUI

/// Under a station's controls on the player screen: the song it's playing
/// (in your library, or Tag Song to put it on the Wishlist), Save Station for a
/// station Spin the Dial found, and Station Info.
struct MacLiveRadioTools: View {
    let library: Library
    let song: Song
    @State private var saved: RadioStationsModel?
    @State private var justSaved = false
    @State private var isSaving = false
    @State private var refusal: String?
    @State private var errorMessage: String?

    private var engine: PlaybackEngine { library.engine }

    var body: some View {
        VStack(spacing: 10) {
            onAirSong
            if !library.settings.settings.lookUpSongsOnline {
                // Covers and song details for what's on air come from MusicBrainz, which is opt-in.
                SettingsLink { Text("Show covers and song details…").font(.callout) }
                    .buttonStyle(.link)
                    .simultaneousGesture(TapGesture().onEnded { UserDefaults.standard.set("radio", forKey: "macSettingsTab") })
                    .help("Turn on Look Up Songs Online in Settings > Radio")
            }
            HStack(spacing: 10) {
                saveStation
                Button("Station Info", systemImage: "antenna.radiowaves.left.and.right", action: openInfo)
                    .buttonStyle(.bordered).controlSize(.regular)
                Button("Song Info", systemImage: "music.note") { library.openOnAirSongInfo() }
                    .buttonStyle(.bordered).controlSize(.regular)
                    .disabled(library.onAir.onAir == nil)
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: song.id) {
            let stations = library.radioStationsModel()
            saved = stations
            justSaved = false
            await stations.load()
        }
        .alert("Couldn't Save to Server", isPresented: Binding(get: { refusal != nil }, set: { if !$0 { refusal = nil } })) {
            Button("Save on This Mac") { save(to: .phone) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(refusal ?? "")\n\nSave it on this Mac instead?")
        }
        .alert("Couldn't Save Station", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: The song on air

    @ViewBuilder private var onAirSong: some View {
        if let match = library.onAir.match {
            Menu {
                Button("Play It Now", systemImage: "play.fill") { engine.play(songs: [match]) }
            } label: {
                Label("In Your Library", systemImage: "music.note.house")
            }
            .menuStyle(.button).fixedSize()
        } else if let onAir = library.onAir.onAir, !library.onAir.isSearching {
            if library.wishlist.contains(onAir) {
                Label("Tagged", systemImage: "checkmark").foregroundStyle(.white.opacity(0.7))
            } else {
                Button("Tag Song", systemImage: "tag") {
                    library.wishlist.add(onAir, station: song.title, details: library.onAirInfo.details)
                }
                .buttonStyle(.bordered)
                .help("Add this song to the Wishlist")
            }
        }
    }

    // MARK: Station

    private var status: SaveStationStatus? {
        guard SpinTheDialModel.isDialed(song), let saved, case .loaded = saved.state,
              let savable = library.spinTheDial.savable(song) else { return nil }
        if justSaved { return .justSaved }
        return saved.contains(stream: savable.stream) ? .alreadySaved : .unsaved
    }

    private enum SaveStationStatus { case unsaved, justSaved, alreadySaved }

    @ViewBuilder private var saveStation: some View {
        switch status {
        case .unsaved:
            Button(isSaving ? "Saving…" : "Save Station", systemImage: "plus.circle") { save(to: nil) }
                .buttonStyle(.bordered).disabled(isSaving)
        case .justSaved:
            Label("Saved", systemImage: "checkmark").foregroundStyle(.white.opacity(0.7))
        case .alreadySaved:
            Label("In Your Stations", systemImage: "checkmark").foregroundStyle(.white.opacity(0.7))
        case nil:
            EmptyView()
        }
    }

    private func save(to place: RadioStationsModel.Place?) {
        guard let saved, let savable = library.spinTheDial.savable(song) else { return }
        let place = place ?? saved.newStationPlace
        isSaving = true
        Task {
            defer { isSaving = false }
            do throws(RadioStationsModel.ChangeError) {
                try await saved.add(savable.draft, details: savable.details, to: place)
                justSaved = true
            } catch {
                if case .server(let reason) = error, place == .server { refusal = reason } else { errorMessage = error.message }
            }
        }
    }

    private func openInfo() {
        let known = (saved?.stations ?? []) + (saved?.phoneStations ?? [])
        guard let subject = StationInfoSubject.playing(
            song, saved: known, tuned: library.spinTheDial.tuned?.station, announced: engine.streamTitle
        ) else { return }
        library.info.open(.station(subject, playing: song.liveStreamURL))
    }
}

/// A station's details: what's known about it, then what Radio Browser and the
/// stream itself say.
struct MacStationInfo: View {
    let library: Library
    let subject: StationInfoSubject
    let playing: URL?
    @State private var model: StationInfoModel
    @Environment(\.dismiss) private var dismiss

    init(library: Library, subject: StationInfoSubject, playing: URL?) {
        self.library = library
        self.subject = subject
        self.playing = playing
        _model = State(initialValue: library.stationInfoModel())
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                MacCover(library: library, coverArtID: subject.coverArtID, corner: 8, placeholder: "dot.radiowaves.left.and.right")
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text(subject.name).font(.title3.bold())
                    if model.isLoading { Text("Looking up…").foregroundStyle(.secondary) }
                }
                Spacer()
            }
            .padding()
            Form {
                ForEach(StationInfo.sections(for: subject, listing: model.listing, headers: model.headers), id: \.title) { section in
                    Section(section.title) {
                        ForEach(section.rows, id: \.label) { row in
                            LabeledContent(row.label) { Text(row.value).textSelection(.enabled) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        .macThemedContent()
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }.padding()
        }
        .frame(width: 480, height: 560)
        .task { await model.load(subject, playing: playing, lookUpOnline: library.settings.settings.findStationsOnline) }
    }
}

/// Song Info for the song a station is playing, when it isn't in the library:
/// what MusicBrainz has, or at least what the station announced.
struct MacOnAirSongInfo: View {
    let library: Library
    let song: OnAirSong
    let details: OnAirDetails?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                MacCover(library: library, coverArtID: details?.coverURL.map(StationLogo.coverArtID), corner: 8)
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text(details?.title ?? song.title).font(.title3.bold())
                    Text(details?.artist ?? song.artist).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding()
            Form {
                ForEach(details?.sections ?? song.sections, id: \.title) { section in
                    Section(section.title) {
                        ForEach(section.rows, id: \.label) { row in
                            LabeledContent(row.label) { Text(row.value).textSelection(.enabled) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        .macThemedContent()
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }.padding()
        }
        .frame(width: 480, height: 460)
    }
}

extension Library {
    /// Song Info for what a station is playing: your copy if it's in the library, else what's known.
    func openOnAirSongInfo() {
        if let match = onAir.match {
            info.open(.song(match))
        } else if let song = onAir.onAir {
            info.open(.onAirSong(song, onAirInfo.details))
        }
    }
}
