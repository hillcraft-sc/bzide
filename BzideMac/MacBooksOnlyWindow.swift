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

    private func row(_ title: String, _ symbol: String, _ target: Place) -> some View {
        MacSidebarRow(title: title, symbol: symbol, isSelected: place == target) {
            place = target
            path = NavigationPath()
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            NavigationSplitView {
                List {
                    Section("Audiobooks") {
                        row("Listen Now", "headphones", .booksHome)
                        row("All Books", "books.vertical", .allBooks)
                        row("Authors", "person.2", .authors)
                        row("Series", "rectangle.stack", .series)
                        if !model.bookDownloads.books.isEmpty {
                            row("Downloaded Books", "arrow.down.circle", .downloadedBooks)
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
                .macThemedContent()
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
            ProgressView().onAppear { Task { try? await model.audiobooks.refreshLibraries() } }
        }
    }
}
