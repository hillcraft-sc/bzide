import NavidromeCore
import SwiftUI

/// The Search tab: for music, or for audiobooks when they're chosen and a
/// server is connected. The Music | Audiobooks switch is here too, so the
/// choice never needs a trip back to Library.
struct SearchTabHome: View {
    let model: AppModel
    /// `nil` in the audiobook-only app.
    let library: Library?
    let focusRequest: Int
    @AppStorage(LibrarySource.storageKey) private var source = LibrarySource.music

    private var isAudiobooks: Bool { model.audiobooks.isConnected && source == .audiobooks }

    var body: some View {
        Group {
            if isAudiobooks {
                AudiobookSearchTab(model: model, focusRequest: focusRequest)
            } else if let library {
                SearchView(library: library, focusRequest: focusRequest)
            } else {
                ConnectMusicPrompt(model: model, title: "Search", showsPicker: false)
            }
        }
        .safeAreaInset(edge: .top) {
            if model.audiobooks.isConnected {
                LibrarySourcePicker()
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
        }
    }
}

struct AudiobookSearchTab: View {
    let model: AppModel
    let focusRequest: Int

    var body: some View {
        if let client = model.audiobooks.client, let libraryID = model.audiobooks.credentials?.libraryID {
            AudiobookSearchContent(
                client: client, libraryID: libraryID, engine: model.books, downloads: model.bookDownloads, focusRequest: focusRequest
            )
            .id(libraryID)
        } else {
            ProgressView().navigationTitle("Search")
        }
    }
}

private struct AudiobookSearchContent: View {
    let client: AudiobookshelfClient
    let libraryID: String
    let engine: AudiobookEngine
    let downloads: BookDownloadManager
    let focusRequest: Int
    @State private var search: AudiobookSearchModel
    @State private var query = ""
    @FocusState private var isSearchFocused: Bool

    init(client: AudiobookshelfClient, libraryID: String, engine: AudiobookEngine, downloads: BookDownloadManager, focusRequest: Int) {
        self.client = client
        self.libraryID = libraryID
        self.engine = engine
        self.downloads = downloads
        self.focusRequest = focusRequest
        _search = State(initialValue: AudiobookSearchModel(client: client, libraryID: libraryID))
    }

    var body: some View {
        List { results }
            .themedList(grouped: true)
            .navigationTitle("Search")
            .searchable(text: $query, prompt: "Books and authors")
            .searchFocused($isSearchFocused)
            .onChange(of: focusRequest, initial: true) { _, request in
                if request > 0 { isSearchFocused = true }
            }
            // A moment after the last keystroke, so typing doesn't ask once per letter.
            .task(id: query) {
                if !query.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
                guard !Task.isCancelled else { return }
                await search.search(query)
            }
            .overlay {
                if search.state == nil {
                    ContentUnavailableView(
                        "Search Audiobooks", systemImage: "magnifyingglass",
                        description: Text("Find a book by its title or author, or an author by name.")
                    )
                }
            }
    }

    @ViewBuilder private var results: some View {
        switch search.state {
        case nil:
            EmptyView()
        case .loading?:
            Section { ProgressView().frame(maxWidth: .infinity) }
        case .failed(let message)?:
            Section { Text(message).foregroundStyle(.secondary) }
        case .loaded(let found)?:
            if !found.authors.isEmpty {
                Section("Authors") {
                    ForEach(found.authors) { author in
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
            if found.books.isEmpty {
                if found.authors.isEmpty { Section { Text("Nothing found.").foregroundStyle(.secondary) } }
            } else {
                Section("Books") {
                    ForEach(found.books) { BookLink(client: client, book: $0, engine: engine, downloads: downloads) }
                }
                .themedRows(grouped: true)
            }
        }
    }
}
