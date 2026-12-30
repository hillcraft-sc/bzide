import AuthenticationServices
import NavidromeCore
import SwiftUI

/// The Settings window (⌘,): a tab for each group of settings, in the Mac's
/// own preference style. Every option here is stored the same way as the
/// iPhone's, by the same models.
struct MacSettings: View {
    let model: AppModel
    /// Which tab is showing; the sidebar's Connect Audiobookshelf link sets it.
    @AppStorage("macSettingsTab") private var tab = "general"

    var body: some View {
        if let library = model.library {
            VStack(spacing: 0) {
                tabStrip(Self.tabs)
                Divider()
                pane(for: tab, library: library)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: 1040, height: 620)
            .macThemedContent()
        } else if model.audiobooks.isConnected {
            // Audiobooks only: a shorter Settings, as on the iPhone.
            VStack(spacing: 0) {
                tabStrip(Self.bookTabs)
                Divider()
                booksOnlyPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: 760, height: 560)
            .macThemedContent()
        } else {
            ContentUnavailableView("Not Connected", systemImage: "gear", description: Text("Connect to a server in the main window first."))
                .frame(width: 520, height: 320)
        }
    }

    private static let tabs: [(id: String, title: String, symbol: String)] = [
        ("general", "General", "gearshape"),
        ("playback", "Playback", "play.circle"),
        ("library", "Library", "square.stack"),
        ("downloads", "Downloads", "arrow.down.circle"),
        ("lyrics", "Lyrics", "quote.bubble"),
        ("radio", "Radio", "dot.radiowaves.left.and.right"),
        ("visualizer", "Visualizer", "waveform"),
        ("equalizer", "Equalizer", "slider.vertical.3"),
        ("wishlist", "Wishlist", "tag"),
        ("data", "Data", "externaldrive"),
        ("audiobooks", "Audiobooks", "books.vertical"),
        ("help", "Help", "questionmark.circle"),
    ]

    private static let bookTabs: [(id: String, title: String, symbol: String)] = [
        ("general", "General", "gearshape"),
        ("audiobooks", "Audiobooks", "books.vertical"),
        ("help", "Help", "questionmark.circle"),
    ]

    @ViewBuilder
    private var booksOnlyPane: some View {
        switch tab {
        case "general": BooksOnlyGeneralPane(model: model)
        case "help": MacHelpPane()
        default: AudiobooksPane(model: model)
        }
    }

    /// The tabs, drawn here: the Mac's own tab strip colors the chosen tab with
    /// the system accent whatever the app's tint.
    private func tabStrip(_ tabs: [(id: String, title: String, symbol: String)]) -> some View {
        HStack(spacing: 4) {
            ForEach(tabs, id: \.id) { item in
                SettingsTabButton(title: item.title, symbol: item.symbol, isSelected: tab == item.id) { tab = item.id }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func pane(for id: String, library: Library) -> some View {
        switch id {
        case "playback": PlaybackPane(model: model, library: library)
        case "library": LibraryPane(library: library)
        case "downloads": DownloadsPane(library: library)
        case "lyrics": LyricsPane(library: library)
        case "radio": RadioPane(library: library)
        case "visualizer": VisualizerPane(library: library)
        case "equalizer": MacEqualizerPanel(equalizer: model.equalizer).padding()
        case "wishlist": WishlistPane(library: library)
        case "data": MacDataPane(model: model, library: library)
        case "audiobooks": AudiobooksPane(model: model)
        case "help": MacHelpPane()
        default: GeneralPane(model: model, library: library)
        }
    }
}

/// General Settings with only Audiobookshelf connected: the look, and a way to add music.
private struct BooksOnlyGeneralPane: View {
    let model: AppModel
    @State private var isConnectingMusic = false

    var body: some View {
        Form {
            AppearanceSection(appearance: model.appearance)
            Section {
                Button("Connect a Music Server…") { isConnectingMusic = true }
            } footer: {
                Text("Adds your Navidrome music to Bzide. Your audiobooks stay connected.")
            }
        }
        .formStyle(.grouped)
        .macThemedContent()
        .sheet(isPresented: $isConnectingMusic) {
            MacSignIn(model: model, allowsAudiobooks: false) { isConnectingMusic = false }
                .frame(width: 640, height: 720)
        }
    }
}

private struct SettingsTabButton: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.themeAccent) private var themeAccent

    private var accent: Color { themeAccent ?? .accentColor }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.title2).frame(height: 26)
                Text(title).font(.caption)
            }
            .foregroundStyle(isSelected ? accent : Color.secondary)
            .frame(width: 78, height: 54)
            .background(isSelected ? accent.opacity(0.16) : Color.clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Panes

private struct GeneralPane: View {
    let model: AppModel
    @Bindable private var settings: StreamingSettingsModel
    @Bindable private var history: PlayHistory
    @Bindable private var profile: ProfileModel
    @State private var isConfirmingSignOut = false
    @State private var isConfirmingRestore = false

    init(model: AppModel, library: Library) {
        self.model = model
        settings = library.settings
        history = library.history
        profile = library.profile
    }

    var body: some View {
        Form {
            MacProfileSection(profile: profile)
            AppearanceSection(appearance: model.appearance)
            Section("Account") {
                if let account = model.account {
                    LabeledContent("Server", value: account.server)
                    LabeledContent("User", value: account.username)
                }
                Button("Sign Out…", role: .destructive) { isConfirmingSignOut = true }
            }
            Section {
                Toggle("Use Simplified Rating", isOn: $settings.settings.useSimplifiedRating)
            } header: {
                Text("Ratings")
            } footer: {
                Text(settings.settings.useSimplifiedRating
                    ? "Rate songs, albums and artists Meh, Like or Love. Your server stores them as 1, 3 and 5 stars."
                    : "Rate with 1 to 5 stars, as in Navidrome. Turn this on to rate Meh, Like or Love instead.")
            }
            Section {
                Toggle("Send Plays to Server", isOn: $settings.settings.sendPlaysToServer)
            } header: {
                Text("Scrobbling")
            } footer: {
                Text("Tells your server what's playing and records each play once it has played for half its length or 4 minutes. To scrobble to Last.fm or ListenBrainz, link them in your server's web interface. Off, nothing about your listening is sent to the server.")
            }
            Section {
                Picker("Keep History For", selection: $history.retention) {
                    ForEach(HistoryRetention.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Button("Clear History", role: .destructive) { history.clear() }
                    .disabled(history.entries.isEmpty)
            } header: {
                Text("Play History")
            } footer: {
                Text("History is kept on this Mac only.")
            }
            Section {
                Button("Restore Default Settings…", role: .destructive) { isConfirmingRestore = true }
            } footer: {
                Text("Puts every setting back to how Bzide starts, with the online services off. Your downloads, history, Wishlist and lyrics timing fixes stay.")
            }
        }
        .formStyle(.grouped)
        .macThemedContent()
        .confirmationDialog("Sign out?", isPresented: $isConfirmingSignOut) {
            Button("Sign Out", role: .destructive) { model.signOut() }
        } message: {
            Text("Downloads and settings for this account are removed from this Mac.")
        }
        .confirmationDialog("Restore default settings?", isPresented: $isConfirmingRestore) {
            Button("Restore Defaults", role: .destructive) { model.restoreDefaultSettings() }
        }
    }
}

private struct PlaybackPane: View {
    @Bindable private var settings: StreamingSettingsModel

    init(model: AppModel, library: Library) { settings = library.settings }

    var body: some View {
        Form {
            Section {
                Picker("Quality", selection: $settings.settings.wifiQuality) {
                    ForEach(StreamQuality.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Streaming")
            } footer: {
                Text("Lower quality uses less data. Changes apply from the next track.")
            }
            Section {
                Picker("Volume Normalization", selection: $settings.settings.volumeNormalization) {
                    ForEach(VolumeNormalization.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle("Keep Spinning", isOn: $settings.settings.keepSpinning)
                Toggle(settings.settings.useSimplifiedRating ? "Include Meh Songs in Mixes" : "Include 1–2 Star Songs in Mixes",
                       isOn: $settings.settings.includeMehInMixes)
                Toggle("Include Favorites in My Cuts", isOn: $settings.settings.myCutsIncludeFavorites)
                Toggle("Sync Queue with Server", isOn: $settings.settings.syncQueueWithServer)
            } header: {
                Text("Playback")
            } footer: {
                Text("Volume Normalization evens out loudness between songs using ReplayGain tags in your files. Keep Spinning: when the queue ends, Bzide spins off from the last song so the music keeps going; Repeat turns it off. Sync Queue with Server saves the queue on your server so you can continue on another device; radio stations aren't saved.")
            }
        }
        .formStyle(.grouped)
        .macThemedContent()
    }
}

private struct LibraryPane: View {
    @Bindable private var settings: StreamingSettingsModel

    init(library: Library) { settings = library.settings }

    private var shelfUsesYears: Binding<Bool> {
        Binding(get: { settings.settings.shelfYears > 0 }, set: { settings.settings.shelfYears = $0 ? 2 : 0 })
    }

    var body: some View {
        Form {
            Section {
                Toggle("Mark Incomplete Albums", isOn: $settings.settings.markIncompleteAlbums)
                Toggle("Look Up Artists Online", isOn: $settings.settings.lookUpArtistsOnline)
            } header: {
                Text("Artists")
            } footer: {
                Text("Mark Incomplete Albums marks the albums you don't have all of. Look Up Artists Online adds biographies from Wikipedia and the releases you don't have, from MusicBrainz and the Cover Art Archive; they get only the artist's name or MusicBrainz ID.")
            }
            Section {
                Toggle("Include Albums Not Played in Years", isOn: shelfUsesYears)
                if settings.settings.shelfYears > 0 {
                    Stepper("Not Played in \(settings.settings.shelfYears) \(settings.settings.shelfYears == 1 ? "Year" : "Years")",
                            value: $settings.settings.shelfYears, in: 1...50)
                }
            } header: {
                Text("The Shelf")
            } footer: {
                Text("The Shelf suggests albums you own but have never played. This includes ones you haven't played for a number of years too.")
            }
        }
        .formStyle(.grouped)
        .macThemedContent()
    }
}

private struct DownloadsPane: View {
    let library: Library
    @Bindable private var settings: StreamingSettingsModel

    init(library: Library) {
        self.library = library
        settings = library.settings
    }
    @State private var isConfirming = false

    var body: some View {
        Form {
            Section {
                Picker("Download Quality", selection: $settings.settings.downloadQuality) {
                    ForEach(StreamQuality.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                LabeledContent("Storage Used", value: library.downloads.totalBytes.formatted(.byteCount(style: .file)))
                Button("Remove All Downloads…", role: .destructive) { isConfirming = true }
                    .disabled(library.downloads.collections.isEmpty)
            } footer: {
                Text("Below Original, the server converts songs to MP3 as they download, which saves space. Changes apply to songs downloaded afterwards.")
            }
        }
        .formStyle(.grouped)
        .macThemedContent()
        .confirmationDialog("Remove all downloads?", isPresented: $isConfirming) {
            Button("Remove All", role: .destructive) { library.downloads.removeAll() }
        }
    }
}

private struct LyricsPane: View {
    @Bindable private var settings: StreamingSettingsModel

    init(library: Library) { settings = library.settings }

    var body: some View {
        Form {
            Section {
                Toggle("Find Lyrics Online", isOn: $settings.settings.findLyricsOnline)
                if settings.settings.findLyricsOnline {
                    Toggle("Wrong Lyrics Button", isOn: $settings.settings.wrongLyricsButton)
                }
            } footer: {
                Text("When your server has no lyrics for a song, or only unsynced ones, look them up on LRCLIB (lrclib.net). This sends the song's title, artist, album and length there. The Wrong Lyrics button tries LRCLIB's next match when the lyrics are for another version of the song.")
            }
        }
        .formStyle(.grouped)
        .macThemedContent()
    }
}

private struct RadioPane: View {
    @Bindable private var settings: StreamingSettingsModel
    private let library: Library
    @State private var isChoosingGenres = false

    init(library: Library) {
        self.library = library
        settings = library.settings
    }

    private var genresSummary: String {
        let genres = settings.settings.spinTheDial.genres
        switch genres.count {
        case 0: return "Any"
        case 1, 2: return genres.joined(separator: ", ")
        default: return "\(genres.count) genres"
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Find Stations Online", isOn: $settings.settings.findStationsOnline)
                Toggle("Look Up Songs Online", isOn: $settings.settings.lookUpSongsOnline)
            } header: {
                Text("Radio")
            } footer: {
                Text("Find Stations Online searches Radio Browser (radio-browser.info); it gets the search text and filters, never your listening history. Look Up Songs Online gets a playing song's details from MusicBrainz and the Cover Art Archive, which get only its artist and title.")
            }
            Section {
                Picker("Mode", selection: $settings.settings.spinTheDial.mode) {
                    ForEach(DialSettings.Mode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                LabeledContent("Genres") {
                    Button(genresSummary + "…") { isChoosingGenres = true }
                }
                Toggle("My Country Only", isOn: $settings.settings.spinTheDial.myCountryOnly)
                Picker("Minimum Quality", selection: $settings.settings.spinTheDial.minimumBitrate) {
                    Text("Any").tag(Int?.none)
                    ForEach(RadioBrowserClient.Query.bitrateChoices, id: \.self) { Text("\($0) kbps").tag(Int?.some($0)) }
                }
            } header: {
                Text("Spin the Dial")
            } footer: {
                Text(settings.settings.findStationsOnline
                    ? "Spin the Dial plays a station picked for you from Radio Browser."
                    : "Spin the Dial needs Find Stations Online. Turn that on above.")
            }
            .disabled(!settings.settings.findStationsOnline)
        }
        .formStyle(.grouped)
        .macThemedContent()
        .sheet(isPresented: $isChoosingGenres) {
            MacDialGenres(model: library.stationSearchModel(), genres: $settings.settings.spinTheDial.genres)
        }
    }
}

private struct VisualizerPane: View {
    @Bindable private var settings: StreamingSettingsModel

    init(library: Library) { settings = library.settings }

    var body: some View {
        Form {
            Section {
                Toggle("Visualizer", isOn: $settings.settings.showsVisualizer)
            } footer: {
                Text("Off, there's no visualizer in the player's menu.")
            }
            Section {
                Toggle("Live Weather", isOn: $settings.settings.liveWeather)
                if settings.settings.liveWeather {
                    Picker("Source", selection: $settings.settings.liveWeatherSource) {
                        ForEach(LiveWeatherProvider.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Toggle("Use My Location", isOn: $settings.settings.liveWeatherUsesLocation)
                    MacWeatherPlaceField(settings: settings)
                }
                AppleWeatherSettingsRow(source: settings.settings.liveWeatherSource)
            } header: {
                Text("Weather (Live)")
            } footer: {
                Text("The Weather (Live) visualizer can show the real weather where you are, from Apple Weather or MET Norway. Either gets your approximate location, rounded to about a kilometer, while the visualizer is open. Off, it shows the time of day only.")
            }
        }
        .formStyle(.grouped)
        .macThemedContent()
    }
}

private struct WishlistPane: View {
    @Bindable var wishlist: Wishlist

    init(library: Library) { wishlist = library.wishlist }

    var body: some View {
        Form {
            Section {
                Toggle("Remove Found Items", isOn: $wishlist.removesFound)
                if wishlist.removesFound {
                    Picker("Remove", selection: $wishlist.removeFoundAfter) {
                        ForEach(FoundSongRemoval.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
            } footer: {
                Text("With this on, something on your Wishlist that turns up in your library is removed from the list.")
            }
            Section {
                Toggle("Show Buy Menu", isOn: $wishlist.showsBuyMenu)
                if wishlist.showsBuyMenu {
                    ForEach(Wishlist.stores, id: \.self) { store in
                        Toggle(store, isOn: Binding(
                            get: { !wishlist.hiddenStores.contains(store) },
                            set: { isOn in if isOn { wishlist.hiddenStores.remove(store) } else { wishlist.hiddenStores.insert(store) } }
                        ))
                    }
                }
            } footer: {
                Text("Nothing is sent to a store until you choose one.")
            }
        }
        .formStyle(.grouped)
        .macThemedContent()
    }
}

/// The user guide and the privacy statement, shown from the app's own copies.
private struct MacHelpPane: View {
    @State private var document = "USER-GUIDE"

    var body: some View {
        VStack(spacing: 0) {
            Picker("Document", selection: $document) {
                Text("Help").tag("USER-GUIDE")
                Text("Privacy").tag("PRIVACY")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding()
            Divider()
            MacMarkdown(name: document).id(document)
        }
    }
}

/// A bundled Markdown file, with its headings styled.
private struct MacMarkdown: View {
    let name: String

    private var lines: [String] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return ["This document isn't available."] }
        return text.components(separatedBy: "\n")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    if line.hasPrefix("### ") {
                        Text(line.dropFirst(4)).font(.headline).padding(.top, 8)
                    } else if line.hasPrefix("## ") {
                        Text(line.dropFirst(3)).font(.title3.bold()).padding(.top, 12)
                    } else if line.hasPrefix("# ") {
                        Text(line.dropFirst(2)).font(.title.bold()).padding(.top, 8)
                    } else if line.trimmingCharacters(in: .whitespaces).isEmpty {
                        Color.clear.frame(height: 2)
                    } else {
                        Text(.init(line))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .textSelection(.enabled)
        }
    }
}

/// Connecting to an Audiobookshelf server, and listening settings once connected.
struct AudiobooksPane: View {
    let model: AppModel
    @State private var address = ""
    @State private var server: (url: URL, info: AudiobookshelfServerInfo)?
    @State private var usesAPIKey = false
    @State private var username = ""
    @State private var password = ""
    @State private var apiKey = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var isConfirmingDisconnect = false
    @State private var webSignIn = WebSignIn()

    private var connection: AudiobookshelfConnection { model.audiobooks }
    private var engine: AudiobookEngine { model.books }

    var body: some View {
        Form {
            if let credentials = connection.credentials {
                connected(credentials)
            } else {
                notConnected
            }
        }
        .formStyle(.grouped)
        .macThemedContent()
        .confirmationDialog("Disconnect Audiobookshelf?", isPresented: $isConfirmingDisconnect) {
            Button("Disconnect", role: .destructive) { connection.disconnect() }
        } message: {
            Text("Bzide forgets this login and removes books downloaded to this Mac. Your books and places stay on the server.")
        }
    }

    // MARK: Not connected

    @ViewBuilder private var notConnected: some View {
        Section {
            TextField("Server", text: $address, prompt: Text("https://books.example.com"))
                .multilineTextAlignment(.leading)
                .disabled(server != nil)
            if server != nil {
                Button("Change Server") { server = nil; errorMessage = nil }
            }
        } header: {
            Text("Audiobookshelf")
        } footer: {
            Text("Your own Audiobookshelf server. Books play in Bzide, and where you are in each one is kept on the server, like the other Audiobookshelf apps.")
        }
        if let server {
            signIn(server.info)
        } else {
            Section {
                Button(isWorking ? "Checking…" : "Continue") { Task { await check() } }
                    .disabled(isWorking || address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        if let errorMessage {
            Section { Text(errorMessage).foregroundStyle(.red) }
        }
    }

    @ViewBuilder private func signIn(_ info: AudiobookshelfServerInfo) -> some View {
        let allowsPassword = info.allowsPassword
        let usingPassword = allowsPassword && !usesAPIKey
        if info.offersSSO {
            Section {
                Button(isWorking ? "Signing in…" : (info.openIDButtonText ?? "Sign in with SSO")) { Task { await signInWithSSO() } }
                    .disabled(isWorking)
            } footer: {
                Text("Opens your server's sign-in page.")
            }
        }
        Section {
            if allowsPassword {
                Picker("Sign In With", selection: $usesAPIKey) {
                    Text("Password").tag(false)
                    Text("API Key").tag(true)
                }
                .pickerStyle(.segmented)
            }
            if usingPassword {
                TextField("Username", text: $username)
                    .multilineTextAlignment(.leading)
                SecureField("Password", text: $password)
                    .multilineTextAlignment(.leading)
            } else {
                SecureField("API Key", text: $apiKey)
                    .multilineTextAlignment(.leading)
            }
            Button(isWorking ? "Signing in…" : "Sign In") { Task { await signInTapped(usingPassword: usingPassword) } }
                .disabled(isWorking || (usingPassword ? username.isEmpty || password.isEmpty : apiKey.isEmpty))
        } footer: {
            if !allowsPassword {
                Text("This server has password sign-in turned off. Use single sign-on above, or an API key from the server's settings.")
            }
        }
    }

    private func check() async {
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do { server = try await connection.inspect(address: address) } catch { errorMessage = error.localizedDescription }
    }

    private func signInTapped(usingPassword: Bool) async {
        guard let server else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            if usingPassword {
                try await connection.signIn(address: server.url.absoluteString, username: username, password: password)
            } else {
                try await connection.signIn(address: server.url.absoluteString, apiKey: apiKey)
            }
            password = ""
            apiKey = ""
            self.server = nil
            try? await connection.refreshLibraries()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func signInWithSSO() async {
        guard let server else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            let session = try await connection.beginSSO(address: server.url.absoluteString)
            let callback = try await webSignIn.run(session.loginPageURL, callbackScheme: AudiobookshelfSSO.callbackScheme)
            try await connection.completeSSO(session, callbackURL: callback)
            self.server = nil
            try? await connection.refreshLibraries()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // The user closed the sheet: nothing went wrong.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Connected

    @ViewBuilder private func connected(_ credentials: AudiobookshelfCredentials) -> some View {
        Section {
            LabeledContent("Signed in as", value: credentials.username)
            LabeledContent("Server", value: credentials.baseURL.host() ?? credentials.baseURL.absoluteString)
            if connection.libraries.count > 1 {
                Picker("Library", selection: Binding(get: { credentials.libraryID ?? "" }, set: { try? connection.selectLibrary($0) })) {
                    ForEach(connection.libraries) { Text($0.name).tag($0.id) }
                }
            }
            Button("Disconnect…", role: .destructive) { isConfirmingDisconnect = true }
        } header: {
            Text("Audiobookshelf")
        } footer: {
            Text("Your books and where you are in each one stay on your server. Bzide sends it what you play, the same as the Audiobookshelf apps do, and nothing anywhere else.")
        }
        .task { try? await connection.refreshLibraries() }
        Section {
            Picker("Skip Back", selection: Binding(get: { engine.skipBackInterval }, set: { engine.skipBackInterval = $0 })) {
                ForEach(AudiobookEngine.choices(AudiobookEngine.skipBackChoices, including: engine.skipBackInterval), id: \.self) {
                    Text("\(Int($0)) seconds").tag($0)
                }
            }
            Picker("Skip Forward", selection: Binding(get: { engine.skipForwardInterval }, set: { engine.skipForwardInterval = $0 })) {
                ForEach(AudiobookEngine.choices(AudiobookEngine.skipForwardChoices, including: engine.skipForwardInterval), id: \.self) {
                    Text("\(Int($0)) seconds").tag($0)
                }
            }
            Picker("Playback Speed", selection: Binding(get: { engine.rate }, set: { engine.rate = $0 })) {
                ForEach(AudiobookEngine.speedChoices, id: \.self) { Text(MacSpeedMenu.text($0)).tag($0) }
            }
        } header: {
            Text("Listening")
        }
    }
}
