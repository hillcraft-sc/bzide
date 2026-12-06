import Foundation
import Observation

extension AudiobookshelfClient.Sort: CaseIterable {
    public static let allCases: [AudiobookshelfClient.Sort] = [.title, .author, .added, .duration]

    public var title: String {
        switch self {
        case .title: "Title"
        case .author: "Author"
        case .added: "Recently Added"
        case .duration: "Length"
        case .sequence: "Series Order"
        }
    }

    /// Newest and longest first read better than oldest and shortest.
    public var startsDescending: Bool { self == .added || self == .duration }
}

/// The audiobook home screen: Continue Listening, Recently Added and the like.
/// A refresh keeps what's on screen if it fails, like `LoadModel`.
@MainActor
@Observable
public final class AudiobookHomeModel {
    public private(set) var state: LoadState<[BookShelf]> = .loading
    public private(set) var refreshError: String?

    @ObservationIgnored private let client: AudiobookshelfClient
    @ObservationIgnored private let libraryID: String
    @ObservationIgnored private var isFetching = false

    public init(client: AudiobookshelfClient, libraryID: String) {
        self.client = client
        self.libraryID = libraryID
    }

    public var shelves: [BookShelf] {
        if case .loaded(let shelves) = state { shelves } else { [] }
    }

    public func load() async {
        guard !isFetching else { return }
        isFetching = true
        defer { isFetching = false }
        refreshError = nil
        if case .loaded = state {} else { state = .loading }
        do {
            state = .loaded(try await client.shelves(in: libraryID))
        } catch {
            if Task.isCancelled { return }
            if case .loaded = state {
                refreshError = error.localizedDescription
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

/// Every book in the library, a page at a time, in the order the user picks.
@MainActor
@Observable
public final class AudiobookListModel {
    public private(set) var state: LoadState<[BookSummary]> = .loading
    public private(set) var total = 0
    public private(set) var isLoadingMore = false
    /// Why the last "load more" failed; scrolling on doesn't retry by itself.
    public private(set) var loadMoreError: String?
    public private(set) var sort: AudiobookshelfClient.Sort
    public private(set) var descending: Bool

    @ObservationIgnored private let client: AudiobookshelfClient
    @ObservationIgnored private let libraryID: String
    @ObservationIgnored private let pageSize: Int
    /// One author's or one series' books only.
    @ObservationIgnored private let filter: AudiobookshelfClient.BookFilter?
    @ObservationIgnored private var nextPage = 0
    /// Bumped by a new sort, so a page still on its way for the old one is dropped.
    @ObservationIgnored private var generation = 0

    public init(
        client: AudiobookshelfClient, libraryID: String, sort: AudiobookshelfClient.Sort = .title, pageSize: Int = 50,
        filter: AudiobookshelfClient.BookFilter? = nil
    ) {
        self.filter = filter
        self.client = client
        self.libraryID = libraryID
        self.sort = sort
        self.descending = sort.startsDescending
        self.pageSize = pageSize
    }

    public var books: [BookSummary] {
        if case .loaded(let books) = state { books } else { [] }
    }

    public var hasMore: Bool { books.count < total }

    /// The first page, replacing the list.
    public func load() async {
        generation += 1
        let mine = generation
        nextPage = 0
        loadMoreError = nil
        isLoadingMore = false
        state = .loading
        do {
            let page = try await client.books(in: libraryID, page: 0, limit: pageSize, sort: sort, descending: descending, filter: filter)
            guard mine == generation else { return }
            total = page.total
            nextPage = 1
            state = .loaded(page.books)
        } catch {
            guard mine == generation, !Task.isCancelled else { return }
            state = .failed(error.localizedDescription)
        }
    }

    public func setSort(_ newSort: AudiobookshelfClient.Sort) async {
        if newSort == sort {
            descending.toggle()
        } else {
            sort = newSort
            descending = newSort.startsDescending
        }
        await load()
    }

    /// Called as a row appears: fetches the next page when it's near the end.
    public func loadMoreIfNeeded(at book: BookSummary) async {
        guard hasMore, !isLoadingMore, loadMoreError == nil, let index = books.firstIndex(where: { $0.id == book.id }),
              index >= books.count - 10 else { return }
        await loadMore()
    }

    /// Also what "Try Again" calls after a failure.
    public func loadMore() async {
        guard hasMore, !isLoadingMore else { return }
        let mine = generation
        isLoadingMore = true
        loadMoreError = nil
        defer { isLoadingMore = false }
        do {
            let page = try await client.books(in: libraryID, page: nextPage, limit: pageSize, sort: sort, descending: descending, filter: filter)
            guard mine == generation else { return }
            nextPage += 1
            total = page.total
            // A book added meanwhile can shift a page; never show one twice.
            let known = Set(books.map(\.id))
            state = .loaded(books + page.books.filter { !known.contains($0.id) })
        } catch {
            guard mine == generation, !Task.isCancelled else { return }
            loadMoreError = error.localizedDescription
        }
    }
}

/// Every author in the library, by name.
@MainActor
@Observable
public final class AudiobookAuthorsModel {
    public private(set) var state: LoadState<[AudiobookAuthor]> = .loading

    @ObservationIgnored private let client: AudiobookshelfClient
    @ObservationIgnored private let libraryID: String

    public init(client: AudiobookshelfClient, libraryID: String) {
        self.client = client
        self.libraryID = libraryID
    }

    public func load() async {
        if case .loaded = state {} else { state = .loading }
        do {
            let authors = try await client.authors(in: libraryID)
            state = .loaded(authors.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
        } catch {
            if Task.isCancelled { return }
            if case .loaded = state {} else { state = .failed(error.localizedDescription) }
        }
    }
}

/// The library's series, a page at a time.
@MainActor
@Observable
public final class AudiobookSeriesModel {
    public private(set) var state: LoadState<[BookSeries]> = .loading
    public private(set) var total = 0
    public private(set) var isLoadingMore = false
    public private(set) var loadMoreError: String?

    @ObservationIgnored private let client: AudiobookshelfClient
    @ObservationIgnored private let libraryID: String
    @ObservationIgnored private let pageSize: Int
    @ObservationIgnored private var nextPage = 0

    public init(client: AudiobookshelfClient, libraryID: String, pageSize: Int = 50) {
        self.client = client
        self.libraryID = libraryID
        self.pageSize = pageSize
    }

    public var series: [BookSeries] {
        if case .loaded(let series) = state { series } else { [] }
    }

    public var hasMore: Bool { series.count < total }

    public func load() async {
        nextPage = 0
        loadMoreError = nil
        state = .loading
        do {
            let page = try await client.series(in: libraryID, page: 0, limit: pageSize)
            total = page.total
            nextPage = 1
            state = .loaded(page.series)
        } catch {
            if !Task.isCancelled { state = .failed(error.localizedDescription) }
        }
    }

    public func loadMoreIfNeeded(at item: BookSeries) async {
        guard hasMore, !isLoadingMore, loadMoreError == nil, let index = series.firstIndex(where: { $0.id == item.id }),
              index >= series.count - 10 else { return }
        await loadMore()
    }

    public func loadMore() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        loadMoreError = nil
        defer { isLoadingMore = false }
        do {
            let page = try await client.series(in: libraryID, page: nextPage, limit: pageSize)
            nextPage += 1
            total = page.total
            let known = Set(series.map(\.id))
            state = .loaded(series + page.series.filter { !known.contains($0.id) })
        } catch {
            if !Task.isCancelled { loadMoreError = error.localizedDescription }
        }
    }
}

/// Searching the library for books and authors.
@MainActor
@Observable
public final class AudiobookSearchModel {
    public private(set) var state: LoadState<BookSearchResults>?

    @ObservationIgnored private let client: AudiobookshelfClient
    @ObservationIgnored private let libraryID: String
    @ObservationIgnored private var latest = ""

    public init(client: AudiobookshelfClient, libraryID: String) {
        self.client = client
        self.libraryID = libraryID
    }

    /// An empty search clears the results. Only the newest search's answer is kept.
    public func search(_ text: String) async {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        latest = query
        guard !query.isEmpty else {
            state = nil
            return
        }
        state = .loading
        do {
            let results = try await client.search(query, in: libraryID)
            guard latest == query else { return }
            state = .loaded(results)
        } catch {
            guard latest == query, !Task.isCancelled else { return }
            state = .failed(error.localizedDescription)
        }
    }
}
