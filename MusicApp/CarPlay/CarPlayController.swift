import CarPlay
import NavidromeCore

/// Builds the CarPlay screens from the same library models the phone uses.
/// CarPlay draws its own UI from templates; this only fills them in.
///
/// Tabs: Recents (recently played albums), Library (Random Mix and Mix My Cuts, Top Rated
/// albums, then buttons for Artists, Albums, Playlists, Favorites, Genres and
/// Downloaded), Radio. CarPlay allows audio apps only a few tabs, so the rest
/// of the library is one tap into Library. Lists of things to play start with
/// Shuffle, in the same section, so CarPlay draws a line under it. Choosing a
/// song plays its list from there and shows CarPlay's Now Playing screen
/// (see `CarPlayNowPlaying`), which runs off the same Now Playing info as
/// the lock screen. While the car moves, CarPlay itself shortens long lists.
final class CarPlayController: NSObject, CPInterfaceControllerDelegate {
    let interfaceController: CPInterfaceController
    let model: AppModel
    /// The Downloaded list while it's open, refreshed each time it shows.
    private var downloadsList: CPListTemplate?
    private var nowPlaying: CarPlayNowPlaying?
    /// Kept so their loads aren't dropped mid-flight.
    var models: [AnyObject] = []
    /// The Audiobooks list while it's showing, refreshed each time it appears.
    var audiobooksList: CPListTemplate?

    init(interfaceController: CPInterfaceController, model: AppModel) {
        self.interfaceController = interfaceController
        self.model = model
        super.init()
        interfaceController.delegate = self
    }

    func start() {
        // Rebuild on sign-in and sign-out, whichever screen CarPlay is on.
        withObservationTracking {
            _ = model.library
            _ = model.audiobooks.isConnected
            _ = model.streamingSettings.settings.carPlayTabOrder
        } onChange: { [weak self] in
            Task { @MainActor in self?.start() }
        }
        let library = model.library
        let hasBooks = model.audiobooks.isConnected
        guard library != nil || hasBooks else {
            showSignIn()
            return
        }
        models = []
        audiobooksList = nil
        nowPlaying?.stop()
        nowPlaying = CarPlayNowPlaying(interfaceController: interfaceController, model: model) { [weak self] id, title in
            guard let library = self?.model.library else { return }
            self?.pushAlbum(id: id, title: title, library)
        }
        // In the user's order (Settings > CarPlay > Tab Order), only what's
        // connected. The car decides how many tabs fit, from the first.
        var available = Set<CarPlayTab>()
        if library != nil { available.formUnion([.recents, .library, .radio]) }
        if hasBooks { available.insert(.audiobooks) }
        let order = CarPlayTab.arranged(model.streamingSettings.settings.carPlayTabOrder, available: available)
        let fitting: [CPListTemplate] = order.prefix(max(CPTabBarTemplate.maximumTabCount, 1)).compactMap { tab in
            switch tab {
            case .recents: library.map { albumsTab($0, title: "Recents", systemImage: "clock", sort: .recentlyPlayed) }
            case .library: library.map { libraryTab($0) }
            case .radio: library.map { radioTab($0) }
            case .audiobooks: audiobooksTab()
            }
        }
        if fitting.count == 1, let only = fitting.first {
            interfaceController.setRootTemplate(only, animated: false, completion: nil)
        } else {
            interfaceController.setRootTemplate(CPTabBarTemplate(templates: fitting), animated: false, completion: nil)
        }
    }

    // MARK: - CPInterfaceControllerDelegate

    func templateWillAppear(_ aTemplate: CPTemplate, animated: Bool) {
        // Downloads change while browsing; the list is local, so rebuilding is cheap.
        if aTemplate === downloadsList, let library = model.library {
            fillDownloads(aTemplate as? CPListTemplate, library)
        }
        // What was listened to since changes Continue Listening.
        if aTemplate === audiobooksList { Task { await fillAudiobooks() } }
    }

    // MARK: - Tabs

    private func showSignIn() {
        let template = CPListTemplate(title: "Music", sections: [])
        template.emptyViewTitleVariants = ["Sign in on your iPhone"]
        interfaceController.setRootTemplate(template, animated: false, completion: nil)
    }

    private func albumsTab(_ library: Library, title: String, systemImage: String, sort: AlbumSort) -> CPListTemplate {
        let template = loadingTemplate(title: title, systemImage: systemImage)
        fillAlbums(template, library.albumsModel(sort: sort), library, shuffle: randomMixItem(library)) { [weak self] in self?.start() }
        return template
    }

    /// The mixes first, as the quickest way to music; then the Top Rated
    /// albums' covers; then the ways in. Both as buttons, two or more to a line.
    private func libraryTab(_ library: Library) -> CPListTemplate {
        let mixes = CPListSection(items: [mixButtons(library)])
        let buttons = CPListSection(items: [libraryButtons(library)])
        let template = CPListTemplate(title: "Library", sections: [mixes, buttons])
        template.tabImage = UIImage(systemName: "music.note.house")
        // Top Rated goes between them once it's loaded (and isn't empty).
        let topRated = library.albumsModel(sort: .highest)
        models.append(topRated)
        Task { [weak self] in
            await topRated.load()
            guard let self, case .loaded(let albums) = topRated.state, !albums.isEmpty else { return }
            template.updateSections([mixes, CPListSection(items: [topRatedRow(albums, library)]), buttons])
        }
        return template
    }

    /// Random Mix and Mix My Cuts, as buttons; each opens Now Playing once
    /// its music starts (or says why it couldn't).
    private func mixButtons(_ library: Library) -> CPListImageRowItem {
        buttonRow([
            ("Random Mix", "shuffle", { [weak self] in
                await library.randomMix.start()
                self?.showNowPlayingOrAlert(library.randomMix.error, library)
            }),
            ("Mix My Cuts", "flame", { [weak self] in
                await library.spinOff.startRated()
                self?.showNowPlayingOrAlert(library.spinOff.notice, library)
            }),
        ])
    }

    /// Artists, Albums, Playlists, Favorites, Genres and Downloaded, as buttons.
    private func libraryButtons(_ library: Library) -> CPListImageRowItem {
        buttonRow([
            ("Artists", "music.microphone", { [weak self] in self?.pushArtists(library) }),
            ("Albums", "square.stack", { [weak self] in self?.pushAlbums(title: "Albums", library.albumsModel(sort: .newest), library) }),
            ("Playlists", "music.note.list", { [weak self] in self?.pushPlaylists(library) }),
            ("Favorites", "heart", { [weak self] in self?.pushFavorites(library) }),
            ("Genres", "guitars", { [weak self] in self?.pushGenres(library) }),
            ("Downloaded", "arrow.down.circle", { [weak self] in self?.pushDownloads(library) }),
        ])
    }

    /// Buttons with an icon and a name, two or more to a line (as the car's
    /// width allows). CarPlay waits for each action to finish.
    private func buttonRow(_ buttons: [(String, String, @MainActor () async -> Void)]) -> CPListImageRowItem {
        let elements = buttons.map { title, symbol, _ in
            let element = CPListImageRowItemCondensedElement(
                image: UIImage(systemName: symbol) ?? UIImage(), imageShape: .roundedRectangle,
                title: title, subtitle: nil, accessorySymbolName: nil
            )
            element.accessibilityLabel = title
            return element
        }
        let row = CPListImageRowItem(text: nil, condensedElements: elements, allowsMultipleLines: true)
        row.listImageRowHandler = { _, index, completion in
            guard buttons.indices.contains(index) else { return completion() }
            Task {
                await buttons[index].2()
                completion()
            }
        }
        return row
    }

    /// The highest rated albums' covers, with their titles; one opens it.
    private func topRatedRow(_ albums: [Album], _ library: Library) -> CPListImageRowItem {
        let shown = Array(albums.prefix(Self.topRatedCount))
        let placeholder = UIImage(systemName: "music.note") ?? UIImage()
        let elements = shown.map { album in
            let element = CPListImageRowItemRowElement(image: placeholder, title: album.name, subtitle: album.artist)
            element.accessibilityLabel = [album.name, album.artist].compactMap { $0 }.joined(separator: ", ")
            return element
        }
        let row = CPListImageRowItem(text: "Top Rated", elements: elements, allowsMultipleLines: false)
        row.listImageRowHandler = { [weak self] _, index, completion in
            if shown.indices.contains(index) { self?.pushAlbum(id: shown[index].id, title: shown[index].name, library) }
            completion()
        }
        let pixels = Int(CPListImageRowItemRowElement.maximumImageSize.width * interfaceController.carTraitCollection.displayScale)
        for (album, element) in zip(shown, elements) {
            guard let cover = album.coverArtID else { continue }
            Task {
                if let image = await library.artwork.image(for: cover, pixels: pixels) { element.image = image }
            }
        }
        return row
    }

    /// Random Mix: what Shuffle does at the top of a list of the whole library.
    private func randomMixItem(_ library: Library, title: String = "Shuffle") -> CPListItem {
        actionItem(title, systemImage: "shuffle") { [weak self] in
            await library.randomMix.start()
            self?.showNowPlayingOrAlert(library.randomMix.error, library)
        }
    }

    /// The saved stations, on the server and this iPhone, by name; with Find
    /// Stations Online on, Spin the Dial first.
    private func radioTab(_ library: Library) -> CPListTemplate {
        let template = loadingTemplate(title: "Radio", systemImage: "dot.radiowaves.left.and.right")
        let stations = library.radioStationsModel()
        models.append(stations)
        Task { [weak self] in
            await stations.load()
            guard let self else { return }
            // Spin the Dial in the stations' section, so a line divides them.
            var items: [CPListTemplateItem] = []
            if library.settings.settings.findStationsOnline {
                items.append(actionItem("Spin the Dial", systemImage: "dial.medium") { [weak self] in
                    await library.spinTheDialNow()
                    self?.showNowPlayingOrAlert(library.spinTheDial.error, library)
                })
            }
            let all = (stations.stations + stations.phoneStations)
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            items += all.prefix(Self.maxItems - items.count).map { station in
                stationItem(station, library)
            }
            if case .failed(let message) = stations.state, stations.phoneStations.isEmpty {
                showError(message, in: template) { [weak self] in self?.start() }
                return
            }
            template.updateSections(items.isEmpty ? [] : [CPListSection(items: items)])
            template.emptyViewTitleVariants = ["No Stations"]
        }
        return template
    }

    /// Downloaded, from Library's buttons (once a tab of its own).
    private func pushDownloads(_ library: Library) {
        let template = CPListTemplate(title: "Downloaded", sections: [])
        template.emptyViewTitleVariants = ["No Downloads"]
        fillDownloads(template, library)
        downloadsList = template
        interfaceController.pushTemplate(template, animated: true, completion: nil)
    }

    private func fillDownloads(_ template: CPListTemplate?, _ library: Library) {
        let collections = library.downloads.collections.sorted { $0.addedAt > $1.addedAt }
        let items = collections.prefix(Self.maxItems).map { collection in
            listItem(collection.name, detail: collection.artist, coverArtID: collection.coverArtID, library) { [weak self] in
                guard let self else { return }
                // From the saved song list, so it works with no connection.
                let current = library.downloads.collection(id: collection.id)?.songs ?? collection.songs
                interfaceController.pushTemplate(songsTemplate(collection.name, songs: current, library), animated: true, completion: nil)
            }
        }
        template?.updateSections([CPListSection(items: items)])
    }

    // MARK: - Library screens

    /// By letter, as on the phone, with the letters as an index.
    private func pushArtists(_ library: Library) {
        let artists = library.artistsModel()
        pushLoaded(title: "Artists", load: artists.load, state: { artists.state }) { [weak self] sections in
            guard let self else { return [] }
            var remaining = Self.maxItems
            // Shuffle first, in its own section: the letters' headers follow.
            var listSections = [CPListSection(items: [self.randomMixItem(library)])]
            remaining -= 1
            for section in sections.prefix(Self.maxSections - 1) where remaining > 0 && !section.artists.isEmpty {
                let items = section.artists.prefix(remaining).map { artist in
                    self.listItem(artist.name, detail: artist.albumCount.map { $0 == 1 ? "1 album" : "\($0) albums" }, coverArtID: artist.coverArtID, library) { [weak self] in
                        self?.pushArtist(artist, library)
                    }
                }
                remaining -= items.count
                listSections.append(CPListSection(items: items, header: section.name, sectionIndexTitle: String(section.name.prefix(1))))
            }
            return listSections
        }
    }

    /// Shuffle all their songs, then their albums.
    private func pushArtist(_ artist: Artist, _ library: Library) {
        let model = library.artistModel(id: artist.id)
        pushLoaded(title: artist.name, load: model.load, state: { model.state }) { [weak self] loaded in
            guard let self else { return [] }
            let shuffle = actionItem("Shuffle", systemImage: "shuffle") { [weak self] in
                guard let songs = try? await library.quickActions.resolve(.artist(id: artist.id)).songs, !songs.isEmpty else {
                    self?.showAlert("Couldn't load \(artist.name)'s songs.")
                    return
                }
                library.engine.playShuffled(songs)
                self?.showNowPlaying()
            }
            let albums = loaded.albums.prefix(Self.maxItems - 1).map { albumItem($0, library) }
            return [CPListSection(items: [shuffle] + albums)]
        }
    }

    /// `shuffle`: what the list's Shuffle plays (a Random Mix unless it's one genre's).
    private func pushAlbums(title: String, _ albums: AlbumsModel, _ library: Library, shuffle: CPListItem? = nil) {
        let shuffle = shuffle ?? randomMixItem(library)
        let template = CPListTemplate(title: title, sections: [])
        template.emptyViewTitleVariants = ["Loading…"]
        interfaceController.pushTemplate(template, animated: true, completion: nil)
        fillAlbums(template, albums, library, shuffle: shuffle) { [weak self] in
            self?.interfaceController.popTemplate(animated: false, completion: nil)
            self?.pushAlbums(title: title, albums, library, shuffle: shuffle)
        }
    }

    private func pushPlaylists(_ library: Library) {
        let playlists = library.playlistsModel()
        pushLoaded(title: "Playlists", load: playlists.load, state: { playlists.state }) { [weak self] list in
            guard let self else { return [] }
            let items = list.prefix(Self.maxItems - 1).map { playlist in
                self.listItem(playlist.name, detail: playlist.songCount.map { "\($0) songs" }, coverArtID: playlist.coverArtID, library) { [weak self] in
                    self?.pushPlaylist(id: playlist.id, title: playlist.name, library)
                }
            }
            return [CPListSection(items: [self.randomMixItem(library)] + items)]
        }
    }

    /// Favorite songs (with Shuffle), then albums, then artists.
    private func pushFavorites(_ library: Library) {
        let favorites = library.favoritesModel()
        pushLoaded(title: "Favorites", load: favorites.load, state: { favorites.state }) { [weak self] result in
            guard let self else { return [] }
            var sections = songSections(result.songs, library, header: "Songs")
            let albums = result.albums.prefix(Self.maxItems).map { albumItem($0, library) }
            if !albums.isEmpty { sections.append(CPListSection(items: albums, header: "Albums", sectionIndexTitle: nil)) }
            let artists = result.artists.prefix(Self.maxItems).map { artist in
                self.listItem(artist.name, detail: nil, coverArtID: artist.coverArtID, library) { [weak self] in
                    self?.pushArtist(artist, library)
                }
            }
            if !artists.isEmpty { sections.append(CPListSection(items: artists, header: "Artists", sectionIndexTitle: nil)) }
            return sections
        }
    }

    private func pushGenres(_ library: Library) {
        let genres = library.genresModel()
        pushLoaded(title: "Genres", load: genres.load, state: { genres.state }) { [weak self] list in
            guard let self else { return [] }
            let items = list.prefix(Self.maxItems - 1).map { genre in
                self.linkItem(genre.name, detail: genre.albumCount.map { $0 == 1 ? "1 album" : "\($0) albums" }, systemImage: "guitars") { [weak self] in
                    self?.pushAlbums(title: genre.name, library.genreAlbumsModel(genre.name), library, shuffle: self?.genreShuffleItem(genre.name, library))
                }
            }
            return [CPListSection(items: [self.randomMixItem(library)] + items)]
        }
    }

    // MARK: - Albums and playlists

    /// One genre's songs, shuffled.
    private func genreShuffleItem(_ genre: String, _ library: Library) -> CPListItem {
        actionItem("Shuffle", systemImage: "shuffle") { [weak self] in
            guard let songs = try? await library.quickActions.resolve(.genre(genre)).songs, !songs.isEmpty else {
                self?.showAlert("Couldn't load \(genre)'s songs.")
                return
            }
            library.engine.playShuffled(songs)
            self?.showNowPlaying()
        }
    }

    private func fillAlbums(_ template: CPListTemplate, _ albums: AlbumsModel, _ library: Library, shuffle: CPListItem, retry: @escaping () -> Void) {
        models.append(albums)
        Task { [weak self] in
            await albums.load()
            guard let self else { return }
            switch albums.state {
            case .loaded(let list):
                let items = list.prefix(Self.maxItems - 1).map { albumItem($0, library) }
                template.updateSections(items.isEmpty ? [] : [CPListSection(items: [shuffle] + items)])
                template.emptyViewTitleVariants = ["No Albums"]
            case .failed(let message):
                showError(message, in: template, retry: retry)
            case .loading:
                break
            }
        }
    }

    private func albumItem(_ album: Album, _ library: Library) -> CPListItem {
        listItem(album.name, detail: album.artist, coverArtID: album.coverArtID, library) { [weak self] in
            self?.pushAlbum(id: album.id, title: album.name, library)
        }
    }

    private func pushAlbum(id: String, title: String, _ library: Library) {
        let model = library.albumModel(id: id)
        pushLoaded(title: title, load: model.load, state: { model.state }) { [weak self] album in
            self?.songSections(album.songs, library) ?? []
        }
    }

    private func pushPlaylist(id: String, title: String, _ library: Library) {
        let model = library.playlistModel(id: id)
        pushLoaded(title: title, load: model.load, state: { model.state }) { [weak self] playlist in
            self?.songSections(playlist.songs, library) ?? []
        }
    }

    /// Pushes a list straight away, filled in when its load finishes.
    func pushLoaded<Value>(
        title: String,
        load: @escaping () async -> Void,
        state: @escaping () -> LoadState<Value>,
        sections: @escaping (Value) -> [CPListSection]
    ) {
        let template = CPListTemplate(title: title, sections: [])
        template.emptyViewTitleVariants = ["Loading…"]
        interfaceController.pushTemplate(template, animated: true, completion: nil)
        Task { [weak self] in
            await load()
            guard let self else { return }
            switch state() {
            case .loaded(let value):
                template.updateSections(sections(value))
                template.emptyViewTitleVariants = ["Nothing Here"]
            case .failed(let message):
                showError(message, in: template) { [weak self] in
                    self?.interfaceController.popTemplate(animated: false, completion: nil)
                    self?.pushLoaded(title: title, load: load, state: state, sections: sections)
                }
            case .loading:
                break
            }
        }
    }

    private func songsTemplate(_ title: String, songs: [Song], _ library: Library) -> CPListTemplate {
        let template = CPListTemplate(title: title, sections: songSections(songs, library))
        template.emptyViewTitleVariants = ["No Songs"]
        return template
    }

    /// Shuffle first, then the songs; choosing one plays the list from it.
    private func songSections(_ songs: [Song], _ library: Library, header: String? = nil) -> [CPListSection] {
        guard !songs.isEmpty else { return [] }
        let shuffle = CPListItem(text: "Shuffle", detailText: nil, image: UIImage(systemName: "shuffle"))
        shuffle.handler = { [weak self] _, completion in
            library.engine.playShuffled(songs)
            self?.showNowPlaying()
            completion()
        }
        let items = songs.prefix(Self.maxItems - 1).enumerated().map { index, song in
            let item = CPListItem(text: song.title, detailText: song.artist)
            item.handler = { [weak self] _, completion in
                library.engine.play(songs: songs, startIndex: index)
                self?.showNowPlaying()
                completion()
            }
            return item
        }
        // One section, so CarPlay draws a line under Shuffle; with a header
        // (Favorites' Songs), Shuffle goes above it, on its own.
        guard let header else { return [CPListSection(items: [shuffle] + items)] }
        return [CPListSection(items: [shuffle]), CPListSection(items: items, header: header, sectionIndexTitle: nil)]
    }

    // MARK: - Radio

    private func stationItem(_ station: RadioStation, _ library: Library) -> CPListItem {
        let item = listItem(station.name, detail: station.details?.summary, coverArtID: station.logoURL.map(StationLogo.coverArtID), library) { [weak self] in
            Task { [weak self] in
                await library.radio.start(station)
                self?.showNowPlayingOrAlert(library.radio.error, library)
            }
        }
        // Plays, rather than opening a list.
        item.accessoryType = .none
        return item
    }

    // MARK: - Now Playing and alerts

    func showNowPlaying() {
        let nowPlaying = CPNowPlayingTemplate.shared
        guard interfaceController.topTemplate !== nowPlaying else { return }
        interfaceController.pushTemplate(nowPlaying, animated: true, completion: nil)
    }

    /// After a mix or station starts: Now Playing, or what went wrong (the
    /// phone shows the same message when it's next opened, so it's
    /// dismissed there only by the user).
    private func showNowPlayingOrAlert(_ error: String?, _ library: Library) {
        if let error, !library.engine.status.isActive {
            showAlert(error)
        } else if library.engine.queue.current != nil {
            showNowPlaying()
        }
    }

    func showAlert(_ message: String) {
        let alert = CPAlertTemplate(titleVariants: [message], actions: [
            CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
                self?.interfaceController.dismissTemplate(animated: true, completion: nil)
            },
        ])
        interfaceController.presentTemplate(alert, animated: true, completion: nil)
    }

    // MARK: - Helpers

    /// CarPlay caps list length and sections; anything past them wouldn't show.
    static var maxItems: Int { CPListTemplate.maximumItemCount }
    static var maxSections: Int { CPListTemplate.maximumSectionCount }
    /// Top Rated's covers; the car shows as many as fit.
    private static let topRatedCount = 8

    func loadingTemplate(title: String, systemImage: String) -> CPListTemplate {
        let template = CPListTemplate(title: title, sections: [])
        template.tabImage = UIImage(systemName: systemImage)
        template.emptyViewTitleVariants = ["Loading…"]
        return template
    }

    /// A row that opens another list.
    func linkItem(_ title: String, detail: String? = nil, systemImage: String, onSelect: @escaping () -> Void) -> CPListItem {
        let item = CPListItem(text: title, detailText: detail, image: UIImage(systemName: systemImage))
        item.accessoryType = .disclosureIndicator
        item.handler = { _, completion in
            onSelect()
            completion()
        }
        return item
    }

    /// A row that starts music. CarPlay shows a spinner on it until it has.
    private func actionItem(_ title: String, systemImage: String, action: @escaping () async -> Void) -> CPListItem {
        let item = CPListItem(text: title, detailText: nil, image: UIImage(systemName: systemImage))
        item.handler = { _, completion in
            Task {
                await action()
                completion()
            }
        }
        return item
    }

    private func listItem(_ title: String, detail: String?, coverArtID: String?, _ library: Library, onSelect: @escaping () -> Void) -> CPListItem {
        let item = CPListItem(text: title.isEmpty ? "Untitled" : title, detailText: detail, image: UIImage(systemName: "music.note"))
        item.accessoryType = .disclosureIndicator
        item.handler = { _, completion in
            onSelect()
            completion()
        }
        if let coverArtID {
            let pixels = Int(CPListItem.maximumImageSize.width * interfaceController.carTraitCollection.displayScale)
            Task {
                if let image = await library.artwork.image(for: coverArtID, pixels: pixels) {
                    item.setImage(image)
                }
            }
        }
        return item
    }

    func showError(_ message: String, in template: CPListTemplate, retry: @escaping () -> Void) {
        let item = CPListItem(text: "Try Again", detailText: message, image: UIImage(systemName: "arrow.clockwise"))
        item.handler = { _, completion in
            retry()
            completion()
        }
        template.updateSections([CPListSection(items: [item])])
    }
}
