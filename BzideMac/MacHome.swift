import NavidromeCore
import SwiftUI

/// Home: the shelves of albums (Recently Added, Recently Played, Spin It Back,
/// The Shelf), each a row of covers. Which show, and in what order, is the same
/// choice as the iPhone's Library screen; the Shelves menu changes it.
struct MacHome: View {
    let model: AppModel
    let library: Library
    let showAll: (Place) -> Void
    @State private var recentlyAdded: LoadModel<[Album]>
    @State private var recentlyPlayed: LoadModel<[Album]>
    @State private var spinItBack: LoadModel<[Album]>
    @State private var theShelf: LoadModel<[Album]>

    init(model: AppModel, library: Library, showAll: @escaping (Place) -> Void) {
        self.model = model
        self.library = library
        self.showAll = showAll
        _recentlyAdded = State(initialValue: library.recentlyAddedModel())
        _recentlyPlayed = State(initialValue: library.recentlyPlayedModel())
        _spinItBack = State(initialValue: library.spinItBackModel())
        _theShelf = State(initialValue: library.theShelfModel())
    }

    private var layout: LibraryLayout { model.libraryLayout.layout }
    private var shelves: [LibraryFeature] { layout.shown.filter(\.isCarousel) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(shelves, id: \.self) { item in shelf(item) }
                if shelves.isEmpty {
                    ContentUnavailableView("No Shelves", systemImage: "eye.slash", description: Text("Choose which shelves Home shows from the Shelves menu."))
                        .padding(60)
                }
            }
            .padding(.bottom, 24)
        }
        .navigationTitle("Home")
        .toolbar {
            ToolbarItem {
                Menu("Shelves", systemImage: "rectangle.split.3x1") {
                    ForEach(LibraryFeature.allCases.filter(\.isCarousel), id: \.self) { item in
                        Toggle(item.title, isOn: Binding(
                            get: { layout.shown.contains(item) },
                            set: { on in
                                var changed = layout
                                changed.setShown(item, on)
                                model.libraryLayout.layout = changed
                            }
                        ))
                    }
                }
                .help("Choose the shelves Home shows")
            }
        }
        // Loads run in their own tasks, not the view's: a view task that is cancelled
        // mid-load (the layout is read again at launch) leaves a model spinning, and
        // the next load is skipped while the cancelled one finishes.
        .onChange(of: layout.shown, initial: true) { Task { await load() } }
        // The Shelf's years setting changes what it picks.
        .onChange(of: library.settings.settings.shelfYears) {
            if layout.shown.contains(.theShelf) { Task { await theShelf.load() } }
        }
    }

    private func load() async {
        let shown = Set(layout.shown)
        async let added: Void = shown.contains(.recentlyAdded) ? recentlyAdded.load() : ()
        async let played: Void = shown.contains(.recentlyPlayed) ? recentlyPlayed.load() : ()
        async let again: Void = shown.contains(.spinItBack) ? spinItBack.load() : ()
        async let shelf: Void = shown.contains(.theShelf) ? theShelf.load() : ()
        _ = await (added, played, again, shelf)
    }

    private func loadModel(_ item: LibraryFeature) -> LoadModel<[Album]> {
        switch item {
        case .recentlyPlayed: recentlyPlayed
        case .spinItBack: spinItBack
        case .theShelf: theShelf
        default: recentlyAdded
        }
    }

    private func emptyText(_ item: LibraryFeature) -> String {
        switch item {
        case .recentlyPlayed: "Nothing played this week"
        case .spinItBack: "Rate or favorite some albums, and ones you haven't played in a while will appear here"
        case .theShelf: "Nothing on the shelf: every album has been played, or your server doesn't say what you've played"
        default: "No albums yet"
        }
    }

    private func seeAll(_ item: LibraryFeature) -> Place? {
        switch item {
        case .recentlyAdded: .albums
        case .recentlyPlayed: .history
        default: nil
        }
    }

    @ViewBuilder private func shelf(_ item: LibraryFeature) -> some View {
        let model = loadModel(item)
        HStack {
            Text(item.title).font(.title2.bold())
            Spacer()
            if let place = seeAll(item) {
                Button("See All") { showAll(place) }.buttonStyle(.link)
            }
        }
        .padding(.horizontal, 24).padding(.top, 16)
        switch model.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity, minHeight: 160)
        case .failed(let message):
            VStack(spacing: 8) {
                Text(message).font(.callout).foregroundStyle(.secondary)
                Button("Try Again") { Task { await model.load() } }
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        case .loaded(let albums) where albums.isEmpty:
            Text(emptyText(item)).foregroundStyle(.secondary).padding(.horizontal, 24)
        case .loaded(let albums):
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 22) {
                    ForEach(albums) { album in
                        NavigationLink(value: album.id) { MacAlbumCell(library: library, album: album) }
                            .buttonStyle(.plain)
                            .frame(width: 170)
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 8)
            }
        }
    }
}
