import NavidromeCore
import SwiftUI

// Audiobooks on the Mac: the shelves, all books, authors, series, and a page
// for each book. They play on the same bar and player screen as music.

/// A pushed book page. Equal by book, whatever the summary says.
struct BookRoute: Hashable {
    let summary: BookSummary
    static func == (lhs: BookRoute, rhs: BookRoute) -> Bool { lhs.summary.id == rhs.summary.id }
    func hash(into hasher: inout Hasher) { hasher.combine(summary.id) }
}

struct AuthorRoute: Hashable { let id: String; let name: String }
struct SeriesRoute: Hashable { let id: String; let name: String }

/// What every audiobook screen needs from the app.
struct MacBookContext {
    let client: AudiobookshelfClient
    let libraryID: String
    let engine: AudiobookEngine
    let downloads: BookDownloadManager

    @MainActor init?(model: AppModel) {
        guard let client = model.audiobooks.client, let libraryID = model.audiobooks.credentials?.libraryID else { return nil }
        self.client = client
        self.libraryID = libraryID
        engine = model.books
        downloads = model.bookDownloads
    }
}

/// A book's cover, from a saved copy or the server.
struct MacBookCover: View {
    let client: AudiobookshelfClient
    let book: BookSummary
    var corner: CGFloat = 6
    @State private var image: PlatformImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(platformImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "book.closed").font(.title).foregroundStyle(.tertiary)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.rect(cornerRadius: corner))
        .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(.primary.opacity(0.1)))
        .task(id: book.id) {
            guard book.hasCover else { return }
            image = await BookCoverLoader.shared.image(for: book.id, pixels: 480, client: client)
        }
    }
}

// MARK: - Grids

struct MacBookCell: View {
    let context: MacBookContext
    let book: BookSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            MacBookCover(client: context.client, book: book)
                .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
            Text(book.title).lineLimit(2).padding(.top, 4)
            if let author = book.author {
                Text(author).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .contentShape(.rect)
        .contextMenu {
            Button("Open", systemImage: "book") {}
            downloadButton
        }
    }

    @ViewBuilder private var downloadButton: some View {
        switch context.downloads.state(ofBook: book.id) {
        case .done, .waiting, .downloading:
            Button("Remove Download", systemImage: "trash") { context.downloads.remove(book.id) }
        default:
            EmptyView()
        }
    }
}

struct MacBookFlow: View {
    let context: MacBookContext
    let books: [BookSummary]
    var onAppear: (BookSummary) async -> Void = { _ in }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 22, alignment: .top)], spacing: 26) {
            ForEach(books) { book in
                NavigationLink(value: BookRoute(summary: book)) { MacBookCell(context: context, book: book) }
                    .buttonStyle(.plain)
                    .task { await onAppear(book) }
            }
        }
        .padding(24)
    }
}

// MARK: - Screens

/// Continue Listening, Recently Added and the other shelves the server offers.
struct MacBooksHome: View {
    let context: MacBookContext
    @State private var home: AudiobookHomeModel

    init(context: MacBookContext) {
        self.context = context
        _home = State(initialValue: AudiobookHomeModel(client: context.client, libraryID: context.libraryID))
    }

    var body: some View {
        ScrollView {
            switch home.state {
            case .loading:
                ProgressView().padding(80)
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't Load Audiobooks", systemImage: "exclamationmark.triangle")
                } description: { Text(message) } actions: {
                    Button("Try Again") { Task { await home.load() } }
                }
            case .loaded(let shelves):
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(shelves) { shelf in
                        Text(shelf.label).font(.title2.bold()).padding(.horizontal, 24).padding(.top, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 22) {
                                ForEach(shelf.books) { book in
                                    NavigationLink(value: BookRoute(summary: book)) { MacBookCell(context: context, book: book) }
                                        .buttonStyle(.plain)
                                        .frame(width: 160)
                                }
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 8)
                        }
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("Listen Now")
        // Not the view's own task: a cancelled load would leave the spinner (as on Home).
        .onAppear { Task { await home.load() } }
    }
}

/// Every book, a page at a time, sortable.
struct MacAllBooks: View {
    let context: MacBookContext
    let title: String
    @State private var model: AudiobookListModel
    private let showsSort: Bool

    init(context: MacBookContext, title: String = "All Books", filter: AudiobookshelfClient.BookFilter? = nil, sort: AudiobookshelfClient.Sort = .title) {
        self.context = context
        self.title = title
        showsSort = sort != .sequence
        _model = State(initialValue: AudiobookListModel(client: context.client, libraryID: context.libraryID, sort: sort, filter: filter))
    }

    var body: some View {
        ScrollView {
            switch model.state {
            case .loading:
                ProgressView().padding(80)
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't Load Books", systemImage: "exclamationmark.triangle")
                } description: { Text(message) } actions: {
                    Button("Try Again") { Task { await model.load() } }
                }
            case .loaded(let books):
                MacBookFlow(context: context, books: books) { await model.loadMoreIfNeeded(at: $0) }
            }
        }
        .navigationTitle(title)
        .toolbar {
            if showsSort {
                ToolbarItem {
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
        }
        .onAppear { if case .loading = model.state { Task { await model.load() } } }
    }
}

struct MacAuthors: View {
    let context: MacBookContext
    @State private var model: AudiobookAuthorsModel

    init(context: MacBookContext) {
        self.context = context
        _model = State(initialValue: AudiobookAuthorsModel(client: context.client, libraryID: context.libraryID))
    }

    var body: some View {
        Group {
            if case .loaded(let authors) = model.state {
                List(authors) { author in
                    NavigationLink(value: AuthorRoute(id: author.id, name: author.name)) {
                        HStack {
                            Text(author.name)
                            Spacer()
                            if author.bookCount > 0 {
                                Text("\(author.bookCount) \(author.bookCount == 1 ? "book" : "books")").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            } else if case .failed(let message) = model.state {
                ContentUnavailableView("Couldn't Load Authors", systemImage: "exclamationmark.triangle", description: Text(message))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Authors")
        .onAppear { if case .loading = model.state { Task { await model.load() } } }
    }
}

struct MacSeries: View {
    let context: MacBookContext
    @State private var model: AudiobookSeriesModel

    init(context: MacBookContext) {
        self.context = context
        _model = State(initialValue: AudiobookSeriesModel(client: context.client, libraryID: context.libraryID))
    }

    var body: some View {
        Group {
            if case .loaded(let series) = model.state {
                List(series) { item in
                    NavigationLink(value: SeriesRoute(id: item.id, name: item.name)) {
                        HStack {
                            Text(item.name)
                            Spacer()
                            Text("\(item.books.count) \(item.books.count == 1 ? "book" : "books")").foregroundStyle(.secondary)
                        }
                    }
                    .task { await model.loadMoreIfNeeded(at: item) }
                }
                .listStyle(.inset)
            } else if case .failed(let message) = model.state {
                ContentUnavailableView("Couldn't Load Series", systemImage: "exclamationmark.triangle", description: Text(message))
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Series")
        .onAppear { if case .loading = model.state { Task { await model.load() } } }
    }
}

/// The books saved on this Mac, reachable without the server.
struct MacDownloadedBooks: View {
    let context: MacBookContext

    var body: some View {
        let books = context.downloads.books
        Group {
            if books.isEmpty {
                ContentUnavailableView("No Downloaded Books", systemImage: "arrow.down.circle", description: Text("Download a book to listen without a connection."))
            } else {
                ScrollView { MacBookFlow(context: context, books: books.map(\.summary)) }
            }
        }
        .navigationTitle("Downloaded Books")
    }
}

// MARK: - A book

struct MacBookPage: View {
    let context: MacBookContext
    let summary: BookSummary
    @State private var model: AudiobookDetailModel
    @State private var bookmarks: AudiobookBookmarksModel
    @State private var renaming: Bookmark?
    @State private var newTitle = ""
    private var engine: AudiobookEngine { context.engine }
    private var downloads: BookDownloadManager { context.downloads }

    init(context: MacBookContext, summary: BookSummary) {
        self.context = context
        self.summary = summary
        _model = State(initialValue: AudiobookDetailModel(
            client: context.client, itemID: summary.id, offlineCopy: { [downloads = context.downloads] in downloads.downloadedBook(summary.id) }
        ))
        _bookmarks = State(initialValue: BookmarksCache.shared.model(client: context.client, itemID: summary.id))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                switch model.state {
                case .loading: ProgressView().frame(maxWidth: .infinity)
                case .failed(let message):
                    VStack(alignment: .leading) {
                        Text(message).foregroundStyle(.secondary)
                        Button("Try Again") { Task { await model.load() } }
                    }
                case .loaded(let book):
                    if model.isOffline {
                        Text("Can't reach the server. Showing the copy saved on this Mac.").font(.callout).foregroundStyle(.secondary)
                    }
                    if let description = book.description, !description.isEmpty {
                        Text(description).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    bookmarksSection(book)
                    chaptersSection(book)
                }
            }
            .padding(28)
        }
        .navigationTitle(summary.title)
        .onAppear { Task { await model.load() } }
        .alert("Rename Bookmark", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newTitle)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { if let renaming { Task { await bookmarks.rename(renaming, to: newTitle) } } }
        }
        .task { await bookmarks.load() }
    }

    // MARK: Header

    private var header: some View {
        let book = model.book
        return HStack(alignment: .bottom, spacing: 24) {
            MacBookCover(client: context.client, book: summary, corner: 8)
                .frame(width: 220, height: 220)
                .shadow(radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 4) {
                Text(book?.title ?? summary.title).font(.title.bold()).lineLimit(3)
                if let subtitle = book?.subtitle ?? summary.subtitle { Text(subtitle).font(.title3).foregroundStyle(.secondary) }
                if let authors = book?.authors, !authors.isEmpty {
                    Text(authors.joined(separator: ", ")).font(.title3).foregroundStyle(.tint)
                } else if let author = summary.author {
                    Text(author).font(.title3).foregroundStyle(.tint)
                }
                if let narrators = book?.narrators, !narrators.isEmpty {
                    Text("Narrated by \(narrators.joined(separator: ", "))").foregroundStyle(.secondary)
                }
                if let series = book?.series, !series.isEmpty {
                    Text(series.joined(separator: ", ")).foregroundStyle(.secondary)
                } else if let series = summary.series {
                    Text(series).foregroundStyle(.secondary)
                }
                let length = book?.duration ?? summary.duration
                if length > 0 {
                    Text(Duration.seconds(length).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let book { controls(book) }
            }
            Spacer()
        }
    }

    private func controls(_ book: Book) -> some View {
        let isCurrent = engine.book?.id == book.id
        let place = isCurrent ? engine.position : engine.resumePosition(of: book)
        let playing = isCurrent && engine.isPlaying
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(playing ? "Pause" : (place > 1 ? "Resume" : "Play"), systemImage: playing ? "pause.fill" : "play.fill") {
                    if playing { engine.pause() } else if isCurrent { engine.play() } else { engine.play(book) }
                }
                .buttonStyle(.borderedProminent)
                downloadButton(book)
            }
            .controlSize(.large)
            if place > 1, book.duration > 0 {
                ProgressView(value: min(place / book.duration, 1)).frame(maxWidth: 360)
                Text("\(bookTimeText(place)) in, \(Duration.seconds(max(book.duration - place, 0)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))) left")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder private func downloadButton(_ book: Book) -> some View {
        switch downloads.state(ofBook: book.id) {
        case .notDownloaded:
            Button("Download", systemImage: "arrow.down.circle") { downloads.download(book) }
        case .waiting:
            Button("Cancel Download", systemImage: "xmark.circle") { downloads.remove(book.id) }
        case .downloading(let progress):
            HStack {
                ProgressView(value: progress).frame(width: 90)
                Button("Cancel", systemImage: "xmark.circle") { downloads.remove(book.id) }.labelStyle(.iconOnly)
            }
        case .done:
            Menu("Downloaded", systemImage: "checkmark.circle.fill") {
                Button("Remove Download", systemImage: "trash", role: .destructive) { downloads.remove(book.id) }
            }
        case .failed(let message):
            Button("Try Again", systemImage: "arrow.clockwise") { downloads.retryFailed(book.id) }
                .help("Download stopped: \(message)")
        }
    }

    // MARK: Bookmarks and chapters

    private func bookmarksSection(_ book: Book) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Bookmarks").font(.title3.bold())
            if let message = bookmarks.errorMessage { Text(message).font(.callout).foregroundStyle(.red) }
            if bookmarks.bookmarks.isEmpty {
                Text("No bookmarks yet. Add one from the player.").foregroundStyle(.secondary)
            }
            ForEach(bookmarks.bookmarks) { bookmark in
                HStack {
                    Text(bookmark.title.isEmpty ? "Bookmark" : bookmark.title)
                    if bookmarks.isWaiting(bookmark) {
                        Image(systemName: "icloud.slash").foregroundStyle(.secondary).help("Waiting to send")
                    }
                    Spacer()
                    Text(bookTimeText(bookmark.time)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .contentShape(.rect)
                .onTapGesture(count: 2) { engine.play(book, from: bookmark.time) }
                .contextMenu {
                    Button("Play from Here", systemImage: "play.fill") { engine.play(book, from: bookmark.time) }
                    Button("Rename…", systemImage: "pencil") { newTitle = bookmark.title; renaming = bookmark }
                    Button("Delete", systemImage: "trash", role: .destructive) { Task { await bookmarks.delete(bookmark) } }
                }
                Divider()
            }
        }
    }

    private func chaptersSection(_ book: Book) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !book.chapters.isEmpty {
                Text("Chapters").font(.title3.bold()).padding(.bottom, 6)
                ForEach(book.chapters) { chapter in
                    HStack {
                        if engine.book?.id == book.id, engine.currentChapter?.id == chapter.id {
                            Image(systemName: "speaker.wave.2.fill").foregroundStyle(.tint)
                        }
                        Text(chapter.title.isEmpty ? "Chapter \(chapter.id + 1)" : chapter.title)
                        Spacer()
                        Text(bookTimeText(chapter.start)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    .contentShape(.rect)
                    .onTapGesture(count: 2) { engine.play(book, from: chapter.start) }
                    .contextMenu {
                        Button("Play from Here", systemImage: "play.fill") { engine.play(book, from: chapter.start) }
                    }
                    Divider()
                }
            }
        }
    }
}

// MARK: - Search

/// Books and authors matching a search, for the search page.
struct MacBookSearchSection: View {
    let context: MacBookContext
    let query: String
    /// Whether anything was found, so the page can say "no results" only when nothing was.
    @Binding var hasResults: Bool
    @State private var model: AudiobookSearchModel

    init(context: MacBookContext, query: String, hasResults: Binding<Bool>) {
        self.context = context
        self.query = query
        _hasResults = hasResults
        _model = State(initialValue: AudiobookSearchModel(client: context.client, libraryID: context.libraryID))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if case .loaded(let results) = model.state {
                if !results.books.isEmpty {
                    Text("Audiobooks").font(.title2.bold()).padding([.horizontal, .top], 24)
                    MacBookFlow(context: context, books: results.books)
                }
                if !results.authors.isEmpty {
                    Text("Authors").font(.title2.bold()).padding(.horizontal, 24)
                    ForEach(results.authors) { author in
                        NavigationLink(value: AuthorRoute(id: author.id, name: author.name)) {
                            Text(author.name).padding(.horizontal, 24).padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if case .loading = model.state {
                ProgressView().controlSize(.small).padding(.horizontal, 24)
            }
        }
        // Typing pauses briefly before a request goes to the server.
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await model.search(query)
        }
        .onChange(of: model.state) { _, state in
            if case .loaded(let results) = state { hasResults = !results.books.isEmpty || !results.authors.isEmpty } else { hasResults = false }
        }
    }
}
