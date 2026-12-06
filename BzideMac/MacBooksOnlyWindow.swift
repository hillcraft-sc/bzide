import NavidromeCore
import SwiftUI

/// The window when only an Audiobookshelf server is connected: the audiobook
/// sidebar, its pages, and the book bar and player screen. Settings holds the rest.
struct MacBooksOnlyWindow: View {
    let model: AppModel
    @State private var place: Place = .booksHome
    @State private var path = NavigationPath()
    @State private var isPlayerOpen = false
    @State private var searchText = ""
    @State private var foundBooks = false

    var body: some View {
        VStack(spacing: 0) {
            NavigationSplitView {
                List(selection: Binding(get: { place }, set: { if let chosen = $0 { place = chosen; path = NavigationPath() } })) {
                    Section("Audiobooks") {
                        Label("Listen Now", systemImage: "headphones").tag(Place.booksHome)
                        Label("All Books", systemImage: "books.vertical").tag(Place.allBooks)
                        Label("Authors", systemImage: "person.2").tag(Place.authors)
                        Label("Series", systemImage: "rectangle.stack").tag(Place.series)
                        if !model.bookDownloads.books.isEmpty {
                            Label("Downloaded Books", systemImage: "arrow.down.circle").tag(Place.downloadedBooks)
                        }
                    }
                }
                .macThemedBar(sidebar: true)
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
            } detail: {
                NavigationStack(path: $path) {
                    detailPage
                        .navigationDestination(for: BookRoute.self) { route in
                            if let books = MacBookContext(model: model) { MacBookPage(context: books, summary: route.summary) }
                        }
                        .navigationDestination(for: AuthorRoute.self) { route in
                            if let books = MacBookContext(model: model) {
                                MacAllBooks(context: books, title: route.name, filter: .author(route.id), sort: .title)
                            }
                        }
                        .navigationDestination(for: SeriesRoute.self) { route in
                            if let books = MacBookContext(model: model) {
                                MacAllBooks(context: books, title: route.name, filter: .series(route.id), sort: .sequence)
                            }
                        }
                }
                .id(place)
            }
            .searchable(text: $searchText, placement: .sidebar, prompt: "Search Audiobooks")
            if model.books.book != nil { MacBookBar(model: model, isPlayerOpen: $isPlayerOpen) }
        }
        .overlay {
            if isPlayerOpen && model.books.book != nil {
                MacBookPlayerScreen(model: model, isOpen: $isPlayerOpen).transition(.opacity)
            }
        }
        .toolbar(isPlayerOpen ? .hidden : .automatic, for: .windowToolbar)
    }

    @ViewBuilder private var detailPage: some View {
        if !searchText.isEmpty, let books = MacBookContext(model: model) {
            ScrollView {
                MacBookSearchSection(context: books, query: searchText, hasResults: $foundBooks)
            }
            .navigationTitle("Search")
        } else {
            page
        }
    }

    @ViewBuilder private var page: some View {
        if let books = MacBookContext(model: model) {
            switch place {
            case .allBooks: MacAllBooks(context: books)
            case .authors: MacAuthors(context: books)
            case .series: MacSeries(context: books)
            case .downloadedBooks: MacDownloadedBooks(context: books)
            default: MacBooksHome(context: books)
            }
        } else {
            ProgressView().task { try? await model.audiobooks.refreshLibraries() }
        }
    }
}
