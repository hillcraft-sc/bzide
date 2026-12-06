import NavidromeCore
import SwiftUI

/// The Library tab with audiobooks chosen: Continue Listening and the other
/// shelves, all books, and search. Opening a book comes with the player.
struct AudiobookLibraryView: View {
    let connection: AudiobookshelfConnection
    let engine: AudiobookEngine
    let downloads: BookDownloadManager

    var body: some View {
        if let client = connection.client, let libraryID = connection.credentials?.libraryID {
            AudiobookHomeContent(client: client, libraryID: libraryID, engine: engine, downloads: downloads)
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
}

private struct AudiobookHomeContent: View {
    let client: AudiobookshelfClient
    let libraryID: String
    let engine: AudiobookEngine
    let downloads: BookDownloadManager
    @State private var home: AudiobookHomeModel
    @State private var list: AudiobookListModel
    @State private var search: AudiobookSearchModel
    @State private var query = ""

    init(client: AudiobookshelfClient, libraryID: String, engine: AudiobookEngine, downloads: BookDownloadManager) {
        self.downloads = downloads
        self.client = client
        self.libraryID = libraryID
        self.engine = engine
        _home = State(initialValue: AudiobookHomeModel(client: client, libraryID: libraryID))
        _list = State(initialValue: AudiobookListModel(client: client, libraryID: libraryID))
        _search = State(initialValue: AudiobookSearchModel(client: client, libraryID: libraryID))
    }

    var body: some View {
        List {
            Section { LibrarySourcePicker() }
            // Always offered, so books on the device can be reached without the server.
            if !downloads.books.isEmpty, query.trimmingCharacters(in: .whitespaces).isEmpty {
                Section {
                    NavigationLink {
                        DownloadedBooksView(client: client, engine: engine, downloads: downloads)
                    } label: {
                        Label("Downloaded", systemImage: "arrow.down.circle")
                    }
                }
                .themedRows(grouped: true)
            }
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                shelves
            } else {
                searchResults
            }
        }
        .themedList(grouped: true)
        .navigationTitle("Library")
        .searchable(text: $query, prompt: "Search Audiobooks")
        // A moment after the last keystroke, so typing doesn't ask once per letter.
        .task(id: query) {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            await search.search(query)
        }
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
                    AllBooksView(client: client, engine: engine, downloads: downloads, model: list)
                } label: {
                    Label("All Books", systemImage: "books.vertical")
                }
            }
            .themedRows(grouped: true)
        }
    }

    // MARK: - Search

    @ViewBuilder private var searchResults: some View {
        switch search.state {
        case nil, .loading?:
            Section { ProgressView().frame(maxWidth: .infinity) }
        case .failed(let message)?:
            Section { Text(message).foregroundStyle(.secondary) }
        case .loaded(let results)?:
            if results.books.isEmpty {
                Section { Text("No books found.").foregroundStyle(.secondary) }
            } else {
                Section("Books") {
                    ForEach(results.books) { BookLink(client: client, book: $0, engine: engine, downloads: downloads) }
                }
                .themedRows(grouped: true)
            }
        }
    }
}

/// Every book, a page at a time, sortable.
private struct AllBooksView: View {
    let client: AudiobookshelfClient
    let engine: AudiobookEngine
    let downloads: BookDownloadManager
    let model: AudiobookListModel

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
        .navigationTitle("All Books")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    ForEach(AudiobookshelfClient.Sort.allCases, id: \.self) { sort in
                        Button {
                            Task { await model.setSort(sort) }
                        } label: {
                            // The current sort shows which way it runs; a tap flips it.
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
        .task { if case .loading = model.state { await model.load() } }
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
