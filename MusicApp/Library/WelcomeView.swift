import NavidromeCore
import SwiftUI

/// The first screen, with nothing connected: what to connect. Either one is
/// enough; the other can be added later in Settings.
struct WelcomeView: View {
    let model: AppModel

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        SignInView(model: model)
                    } label: {
                        choice("Music", detail: "Navidrome server, or try the demo", systemImage: "music.note")
                    }
                    NavigationLink {
                        AudiobooksSettingsView(connection: model.audiobooks, engine: model.books)
                    } label: {
                        choice("Audiobooks", detail: "Audiobookshelf server", systemImage: "books.vertical")
                    }
                } header: {
                    Text("What do you want to connect?")
                } footer: {
                    Text("Bzide plays from your own servers. Connect one or both; you can add the other any time in Settings.")
                }
                .themedRows(grouped: true)
            }
            .themedList(grouped: true)
            .readableWidth()
            .navigationTitle("Welcome to Bzide")
        }
    }

    private func choice(_ title: String, detail: String, systemImage: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: systemImage)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// What the Music side of the audiobook-only app shows: how to connect a
/// music server.
struct ConnectMusicPrompt: View {
    let model: AppModel
    let title: String
    /// The Library tab has the Music | Audiobooks switch as its first row;
    /// the Search tab draws it above this instead.
    let showsPicker: Bool

    var body: some View {
        List {
            if showsPicker { Section { LibrarySourcePicker() } }
            Section {
                NavigationLink {
                    SignInView(model: model)
                } label: {
                    Label("Connect a Music Server", systemImage: "music.note")
                }
            } footer: {
                Text("Add a Navidrome server to play your music here too. Your audiobooks stay as they are.")
            }
            .themedRows(grouped: true)
        }
        .themedList(grouped: true)
        .navigationTitle(title)
    }
}

/// The Library tab when only an audiobook server is connected.
struct BookOnlyLibraryHome: View {
    let model: AppModel
    @AppStorage(LibrarySource.storageKey) private var source = LibrarySource.music

    var body: some View {
        if source == .audiobooks {
            AudiobookLibraryView(model: model)
        } else {
            ConnectMusicPrompt(model: model, title: "Library", showsPicker: true)
                .toolbar { ToolbarItem { SettingsToolbarLink(model: model, library: nil) } }
        }
    }
}

/// Library and Search tabs with the audiobook mini player above the tab bar,
/// for someone who uses Bzide only for audiobooks.
struct BookOnlyRootView: View {
    let model: AppModel
    @State private var isNowPlayingOpen = false
    @State private var tab = RootTab.library
    @AppStorage(LibrarySource.storageKey) private var source = LibrarySource.music

    private enum RootTab: Hashable {
        case library, search
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Library", systemImage: "books.vertical", value: RootTab.library) {
                NavigationStack { BookOnlyLibraryHome(model: model) }
            }
            Tab(value: RootTab.search, role: .search) {
                NavigationStack { SearchTabHome(model: model, library: nil, focusRequest: 0) }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewBottomAccessory {
            BookMiniPlayer(engine: model.books, client: model.audiobooks.client) { isNowPlayingOpen = true }
        }
        .nowPlaying(isPresented: $isNowPlayingOpen) {
            BookNowPlayingView(engine: model.books, client: model.audiobooks.client, sleepTimer: model.bookSleepTimer)
        }
        // Starts on the books, as that is what was connected.
        .onAppear { source = .audiobooks }
        // The Now Playing widget opens the player (bzide://now-playing).
        .onOpenURL { url in
            if url == WidgetLinks.nowPlaying { isNowPlayingOpen = model.books.book != nil }
        }
        .task { model.prepareBookServices() }
    }
}

/// Settings when only an audiobook server is connected: what doesn't need a
/// music library.
struct BookOnlySettingsView: View {
    let model: AppModel
    @Bindable private var appearance: AppearanceModel
    @Bindable private var settings: StreamingSettingsModel

    init(model: AppModel) {
        self.model = model
        appearance = model.appearance
        settings = model.streamingSettings
    }

    var body: some View {
        Form {
            AppearanceSection(appearance: appearance)
            Section {
                NavigationLink {
                    AudiobooksSettingsView(connection: model.audiobooks, engine: model.books)
                } label: {
                    HStack {
                        Label("Audiobooks", systemImage: "books.vertical")
                        Spacer()
                        Text(model.audiobooks.credentials?.baseURL.host() ?? "Not Connected").foregroundStyle(.secondary)
                    }
                }
            }
            .themedRows(grouped: true)
            Section {
                Toggle("Download over Cellular", isOn: $settings.settings.downloadOverCellular)
            } header: {
                Text("Downloads")
            } footer: {
                Text("Books download over Wi-Fi only unless this is on.")
            }
            .themedRows(grouped: true)
            Section {
                NavigationLink {
                    SignInView(model: model)
                } label: {
                    Label("Connect a Music Server", systemImage: "music.note")
                }
            } footer: {
                Text("Add a Navidrome server to play your music here too.")
            }
            .themedRows(grouped: true)
            Section {
                NavigationLink {
                    DocumentView("USER-GUIDE", title: "Help")
                } label: {
                    Label("Help", systemImage: "questionmark.circle")
                }
                NavigationLink {
                    DocumentView("PRIVACY", title: "Privacy")
                } label: {
                    Label("Privacy", systemImage: "hand.raised")
                }
            }
            .themedRows(grouped: true)
            AboutSection()
        }
        .themedList(grouped: true)
        .readableWidth()
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
