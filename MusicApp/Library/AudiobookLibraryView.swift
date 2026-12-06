import NavidromeCore
import SwiftUI

/// The Library tab with audiobooks chosen: Continue Listening and the other
/// shelves, all books, authors and series. (Search is the Search tab's.)
struct AudiobookLibraryView: View {
    let model: AppModel
    let library: Library

    private var connection: AudiobookshelfConnection { model.audiobooks }

    var body: some View {
        Group {
            if let client = connection.client, let libraryID = connection.credentials?.libraryID {
                AudiobookHomeContent(client: client, libraryID: libraryID, engine: model.books, downloads: model.bookDownloads)
                    // Another library (picked in Settings) is a fresh screen.
                    .id(libraryID)
            } else {
                List {
                    Section { LibrarySourcePicker() }
                    Section { ProgressView().frame(maxWidth: .infinity) }
                }
                .themedList(grouped: true)
                .navigationTitle("Library")
                // The server's libraries aren't known until they're fetched.
                .task { try? await connection.refreshLibraries() }
            }
        }
        // The same Settings button as the music Library.
        .toolbar {
            ToolbarItem { SettingsToolbarLink(model: model, library: library) }
        }
    }
}

private struct AudiobookHomeContent: View {
    let client: AudiobookshelfClient
    let libraryID: String
    let engine: AudiobookEngine
    let downloads: BookDownloadManager
    @State private var home: AudiobookHomeModel
    @State private var list: AudiobookListModel

    init(client: AudiobookshelfClient, libraryID: String, engine: AudiobookEngine, downloads: BookDownloadManager) {
        self.downloads = downloads
        self.client = client
        self.libraryID = libraryID
        self.engine = engine
        _home = State(initialValue: AudiobookHomeModel(client: client, libraryID: libraryID))
        _list = State(initialValue: AudiobookListModel(client: client, libraryID: libraryID))
    }

    var body: some View {
        List {
            Section { LibrarySourcePicker() }
            // Always offered, so books on the device can be reached without the server.
            if !downloads.books.isEmpty {
                Section {
                    NavigationLink {
                        DownloadedBooksView(client: client, engine: engine, downloads: downloads)
                    } label: {
                        Label("Downloaded", systemImage: "arrow.down.circle")
                    }
                }
                .themedRows(grouped: true)
            }
            shelves
        }
        .themedList(grouped: true)
        .navigationTitle("Library")
        .task { await home.load() }
        .refreshable { await home.load() }
    }

    // MARK: - Shelves

    @ViewBuilder private var shelves: some View {
        switch home.state {
        case .loading:
            Section { ProgressView().frame(maxWidth: .infinity) }
        case .failed(let message):
            Section {
                Text(message).foregroundStyle(.secondary)
                Button("Try Again") { Task { await home.load() } }
            }
        case .loaded(let shelves):
            if let error = home.refreshError {
                Section { Text("Couldn't refresh: \(error)").font(.footnote).foregroundStyle(.secondary) }
            }
            ForEach(shelves) { shelf in
                Section(shelf.label) {
                    ForEach(shelf.books) { BookLink(client: client, book: $0, engine: engine, downloads: downloads) }
                }
                .themedRows(grouped: true)
            }
            Section {
                NavigationLink {
                    BookListView(title: "All Books", client: client, engine: engine, downloads: downloads, model: list, showsSort: true)
                } label: {
                    Label("All Books", systemImage: "books.vertical")
                }
                NavigationLink {
                    AuthorsView(client: client, libraryID: libraryID, engine: engine, downloads: downloads)
                } label: {
                    Label("Authors", systemImage: "person.2")
                }
                NavigationLink {
                    SeriesListView(client: client, libraryID: libraryID, engine: engine, downloads: downloads)
                } label: {
                    Label("Series", systemImage: "rectangle.stack")
                }
            }
            .themedRows(grouped: true)
        }
    }
}

/// Every book, a page at a time, sortable.
struct BookListView: View {
    let title: String
    let client: AudiobookshelfClient
    let engine: AudiobookEngine
    let downloads: BookDownloadManager
    let model: AudiobookListModel
    /// Off for a series, which is always in its own order.
    let showsSort: Bool

    var body: some View {
        List {
            switch model.state {
            case .loading:
                Section { ProgressView().frame(maxWidth: .infinity) }
            case .failed(let message):
                Section {
                    Text(message).foregroundStyle(.secondary)
                    Button("Try Again") { Task { await model.load() } }
                }
            case .loaded(let books):
                Section {
                    ForEach(books) { book in
                        BookLink(client: client, book: book, engine: engine, downloads: downloads)
                            .task { await model.loadMoreIfNeeded(at: book) }
                    }
                    if let error = model.loadMoreError {
                        Text("Couldn't load more: \(error)").font(.footnote).foregroundStyle(.secondary)
                        Button("Try Again") { Task { await model.loadMore() } }
                    } else if model.isLoadingMore {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                } footer: {
                    Text("\(model.total) books")
                }
                .themedRows(grouped: true)
            }
        }
        .themedList(grouped: true)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsSort {
                ToolbarItem(placement: .primaryAction) { sortMenu }
            }
        }
        .task { if case .loading = model.state { await model.load() } }
    }

    /// The current sort shows which way it runs; a tap on it flips it.
    private var sortMenu: some View {
        Menu("Sort", systemImage: "arrow.up.arrow.down") {
            ForEach(AudiobookshelfClient.Sort.allCases, id: \.self) { sort in
                Button {
                    Task { await model.setSort(sort) }
                } label: {
                    if sort == model.sort {
                        Label("\(sort.title), \(model.descending ? "Descending" : "Ascending")", systemImage: model.descending ? "chevron.down" : "chevron.up")
                    } else {
                        Text(sort.title)
                    }
                }
            }
        }
    }
}

/// A row that opens the book.
struct BookLink: View {
    let client: AudiobookshelfClient
    let book: BookSummary
    let engine: AudiobookEngine
    let downloads: BookDownloadManager

    var body: some View {
        NavigationLink {
            BookDetailView(client: client, summary: book, engine: engine, downloads: downloads)
        } label: {
            BookRow(client: client, book: book)
        }
    }
}

struct BookRow: View {
    let client: AudiobookshelfClient
    let book: BookSummary

    var body: some View {
        HStack(spacing: 12) {
            BookCoverView(client: client, book: book, side: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title).lineLimit(2)
                if let author = book.author {
                    Text(author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                if book.duration > 0 {
                    Text(Duration.seconds(book.duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel([book.title, book.author.map { "by \($0)" }, book.duration > 0
            ? Duration.seconds(book.duration).formatted(.units(allowed: [.hours, .minutes], width: .wide)) : nil]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

/// A filtered list of books (one author's, or one series'), with its own model.
struct FilteredBooksView: View {
    let title: String
    let client: AudiobookshelfClient
    let engine: AudiobookEngine
    let downloads: BookDownloadManager
    let showsSort: Bool
    @State private var model: AudiobookListModel

    init(
        title: String, client: AudiobookshelfClient, libraryID: String, engine: AudiobookEngine, downloads: BookDownloadManager,
        filter: AudiobookshelfClient.BookFilter, sort: AudiobookshelfClient.Sort
    ) {
        self.title = title
        self.client = client
        self.engine = engine
        self.downloads = downloads
        showsSort = sort != .sequence
        _model = State(initialValue: AudiobookListModel(client: client, libraryID: libraryID, sort: sort, filter: filter))
    }

    var body: some View {
        BookListView(title: title, client: client, engine: engine, downloads: downloads, model: model, showsSort: showsSort)
    }
}

struct AuthorRow: View {
    let author: AudiobookAuthor

    var body: some View {
        HStack {
            Text(author.name)
            Spacer()
            if author.bookCount > 0 { Text("\(author.bookCount)").foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(author.bookCount > 0
            ? "\(author.name), \(author.bookCount) \(author.bookCount == 1 ? "book" : "books")" : author.name)
    }
}

struct AuthorsView: View {
    let client: AudiobookshelfClient
    let libraryID: String
    let engine: AudiobookEngine
    let downloads: BookDownloadManager
    @State private var model: AudiobookAuthorsModel

    init(client: AudiobookshelfClient, libraryID: String, engine: AudiobookEngine, downloads: BookDownloadManager) {
        self.client = client
        self.libraryID = libraryID
        self.engine = engine
        self.downloads = downloads
        _model = State(initialValue: AudiobookAuthorsModel(client: client, libraryID: libraryID))
    }

    var body: some View {
        List {
            switch model.state {
            case .loading:
                Section { ProgressView().frame(maxWidth: .infinity) }
            case .failed(let message):
                Section {
                    Text(message).foregroundStyle(.secondary)
                    Button("Try Again") { Task { await model.load() } }
                }
            case .loaded(let authors):
                Section {
                    ForEach(authors) { author in
                        NavigationLink {
                            FilteredBooksView(
                                title: author.name, client: client, libraryID: libraryID, engine: engine, downloads: downloads,
                                filter: .author(author.id), sort: .title
                            )
                        } label: {
                            AuthorRow(author: author)
                        }
                    }
                }
                .themedRows(grouped: true)
            }
        }
        .themedList(grouped: true)
        .navigationTitle("Authors")
        .navigationBarTitleDisplayMode(.inline)
        .task { if case .loading = model.state { await model.load() } }
        .refreshable { await model.load() }
    }
}

struct SeriesListView: View {
    let client: AudiobookshelfClient
    let libraryID: String
    let engine: AudiobookEngine
    let downloads: BookDownloadManager
    @State private var model: AudiobookSeriesModel

    init(client: AudiobookshelfClient, libraryID: String, engine: AudiobookEngine, downloads: BookDownloadManager) {
        self.client = client
        self.libraryID = libraryID
        self.engine = engine
        self.downloads = downloads
        _model = State(initialValue: AudiobookSeriesModel(client: client, libraryID: libraryID))
    }

    var body: some View {
        List {
            switch model.state {
            case .loading:
                Section { ProgressView().frame(maxWidth: .infinity) }
            case .failed(let message):
                Section {
                    Text(message).foregroundStyle(.secondary)
                    Button("Try Again") { Task { await model.load() } }
                }
            case .loaded(let all):
                Section {
                    ForEach(all) { series in
                        NavigationLink {
                            FilteredBooksView(
                                title: series.name, client: client, libraryID: libraryID, engine: engine, downloads: downloads,
                                filter: .series(series.id), sort: .sequence
                            )
                        } label: {
                            HStack {
                                Text(series.name)
                                Spacer()
                                if !series.books.isEmpty { Text("\(series.books.count)").foregroundStyle(.secondary) }
                            }
                            .accessibilityElement(children: .combine)
                        }
                        .task { await model.loadMoreIfNeeded(at: series) }
                    }
                    if let error = model.loadMoreError {
                        Text("Couldn't load more: \(error)").font(.footnote).foregroundStyle(.secondary)
                        Button("Try Again") { Task { await model.loadMore() } }
                    } else if model.isLoadingMore {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .themedRows(grouped: true)
            }
        }
        .themedList(grouped: true)
        .navigationTitle("Series")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if case .loaded(let all) = model.state, all.isEmpty {
                ContentUnavailableView("No Series", systemImage: "rectangle.stack", description: Text("None of your books are in a series."))
            }
        }
        .task { if case .loading = model.state { await model.load() } }
        .refreshable { await model.load() }
    }
}
