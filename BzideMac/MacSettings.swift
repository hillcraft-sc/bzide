import NavidromeCore
import SwiftUI

/// The Settings window (⌘,): a tab for each group of settings, in the Mac's
/// own preference style. Every option here is stored the same way as the
/// iPhone's, by the same models.
struct MacSettings: View {
    let model: AppModel

    var body: some View {
        if let library = model.library {
            TabView {
                Tab("General", systemImage: "gearshape") { GeneralPane(model: model, library: library) }
                Tab("Playback", systemImage: "play.circle") { PlaybackPane(model: model, library: library) }
                Tab("Library", systemImage: "square.stack") { LibraryPane(library: library) }
                Tab("Downloads", systemImage: "arrow.down.circle") { DownloadsPane(library: library) }
                Tab("Lyrics", systemImage: "quote.bubble") { LyricsPane(library: library) }
                Tab("Radio", systemImage: "dot.radiowaves.left.and.right") { RadioPane(library: library) }
                Tab("Visualizer", systemImage: "waveform") { VisualizerPane(library: library) }
                Tab("Equalizer", systemImage: "slider.vertical.3") { MacEqualizerPanel(equalizer: model.equalizer).padding() }
                Tab("Wishlist", systemImage: "tag") { WishlistPane(library: library) }
                Tab("Help", systemImage: "questionmark.circle") { MacHelpPane() }
            }
            .frame(width: 640, height: 560)
        } else {
            ContentUnavailableView("Not Connected", systemImage: "gear", description: Text("Connect to a server in the main window first."))
                .frame(width: 520, height: 320)
        }
    }
}

// MARK: - Panes

private struct GeneralPane: View {
    let model: AppModel
    @Bindable private var settings: StreamingSettingsModel
    @Bindable private var history: PlayHistory
    @State private var isConfirmingSignOut = false
    @State private var isConfirmingRestore = false

    init(model: AppModel, library: Library) {
        self.model = model
        settings = library.settings
        history = library.history
    }

    var body: some View {
        Form {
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
    }
}

private struct RadioPane: View {
    @Bindable private var settings: StreamingSettingsModel

    init(library: Library) { settings = library.settings }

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
                }
            } header: {
                Text("Weather (Live)")
            } footer: {
                Text("The Weather (Live) visualizer can show the real weather where you are, from Apple Weather or MET Norway. Either gets your approximate location, rounded to about a kilometer, while the visualizer is open. Off, it shows the time of day only.")
            }
        }
        .formStyle(.grouped)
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
