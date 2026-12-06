import Foundation
import Testing
@testable import NavidromeCore

@MainActor
struct AudiobookBrowseModelTests {
    private let base = URL(string: "https://books.example.test")!

    private func client(_ transport: FakeTransport) -> AudiobookshelfClient {
        AudiobookshelfClient(baseURL: base, auth: .apiKey("key"), deviceID: "d", transport: transport)
    }

    private func page(_ ids: [String], total: Int) -> String {
        let results = ids.map { #"{"id":"\#($0)","media":{"metadata":{"title":"Book \#($0)"},"duration":60}}"# }
        return #"{"results":[\#(results.joined(separator: ","))],"total":\#(total),"page":0}"#
    }

    // MARK: Home

    @Test func theHomeScreenLoadsItsShelves() async throws {
        let model = AudiobookHomeModel(client: client(FakeTransport(.json(try Fixture.json("abs-personalized")))), libraryID: "lib-1")
        #expect(model.shelves.isEmpty)
        await model.load()
        #expect(model.shelves.map(\.id) == ["continue-listening", "recently-added", "discover"])
    }

    @Test func aFailedFirstLoadIsAnError() async {
        let model = AudiobookHomeModel(client: client(FakeTransport(.json("oops", status: 500))), libraryID: "lib-1")
        await model.load()
        if case .failed = model.state {} else { Issue.record("Expected a failure") }
    }

    @Test func aFailedRefreshKeepsWhatWasShown() async throws {
        let model = AudiobookHomeModel(
            client: client(FakeTransport(.json(try Fixture.json("abs-personalized")), .json("oops", status: 500))), libraryID: "lib-1"
        )
        await model.load()
        await model.load()
        #expect(model.shelves.count == 3)
        #expect(model.refreshError != nil)
    }

    // MARK: All books

    @Test func theListLoadsThePageForTheSort() async throws {
        let transport = FakeTransport(.json(page(["a", "b"], total: 2)))
        let model = AudiobookListModel(client: client(transport), libraryID: "lib-1", sort: .added)
        await model.load()
        #expect(model.books.map(\.id) == ["a", "b"])
        #expect(!model.hasMore)
        let query = try #require(await transport.requests.first?.url).queryParameters
        #expect(query["sort"] == "addedAt")
        // Newest first by default for the date.
        #expect(query["desc"] == "1")
        #expect(query["page"] == "0")
    }

    @Test func scrollingNearTheEndFetchesTheNextPageOnce() async throws {
        let ids = (0..<12).map { "b\($0)" }
        let transport = FakeTransport(.json(page(ids, total: 14)), .json(page(["b12", "b13"], total: 14)))
        let model = AudiobookListModel(client: client(transport), libraryID: "lib-1", pageSize: 12)
        await model.load()
        #expect(model.hasMore)
        // An early row fetches nothing.
        await model.loadMoreIfNeeded(at: model.books[0])
        #expect(await transport.requests.count == 1)
        await model.loadMoreIfNeeded(at: model.books[11])
        #expect(model.books.count == 14)
        #expect(try #require(await transport.requests.last?.url).queryParameters["page"] == "1")
        await model.loadMoreIfNeeded(at: model.books[13])
        #expect(await transport.requests.count == 2)
    }

    @Test func aBookTheNextPageRepeatsIsNotShownTwice() async {
        let transport = FakeTransport(.json(page(["a", "b"], total: 3)), .json(page(["b", "c"], total: 3)))
        let model = AudiobookListModel(client: client(transport), libraryID: "lib-1", pageSize: 2)
        await model.load()
        await model.loadMore()
        #expect(model.books.map(\.id) == ["a", "b", "c"])
    }

    @Test func aFailedNextPageWaitsForAnExplicitRetry() async {
        let ids = (0..<10).map { "b\($0)" }
        let transport = FakeTransport(.json(page(ids, total: 20)), .json("oops", status: 500), .json(page(["x"], total: 20)))
        let model = AudiobookListModel(client: client(transport), libraryID: "lib-1", pageSize: 10)
        await model.load()
        await model.loadMoreIfNeeded(at: model.books[9])
        #expect(model.loadMoreError != nil)
        #expect(model.books.count == 10)
        // Scrolling on doesn't hammer the server.
        await model.loadMoreIfNeeded(at: model.books[9])
        #expect(await transport.requests.count == 2)
        await model.loadMore()
        #expect(model.loadMoreError == nil)
        #expect(model.books.count == 11)
    }

    @Test func changingTheSortReplacesTheListAndTheSameSortFlipsIt() async throws {
        let transport = FakeTransport(.json(page(["a"], total: 1)), .json(page(["b"], total: 1)), .json(page(["c"], total: 1)))
        let model = AudiobookListModel(client: client(transport), libraryID: "lib-1")
        await model.load()
        await model.setSort(.author)
        #expect(model.books.map(\.id) == ["b"])
        #expect(try #require(await transport.requests.last?.url).queryParameters["sort"] == "media.metadata.authorName")
        #expect(!model.descending)
        await model.setSort(.author)
        #expect(model.descending)
        #expect(model.books.map(\.id) == ["c"])
    }

    @Test func aFailedFirstPageIsAnError() async {
        let model = AudiobookListModel(client: client(FakeTransport(.json("oops", status: 500))), libraryID: "lib-1")
        await model.load()
        if case .failed = model.state {} else { Issue.record("Expected a failure") }
    }

    // MARK: Search

    @Test func searchFindsBooksAndEmptyClears() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-search")))
        let model = AudiobookSearchModel(client: client(transport), libraryID: "lib-1")
        await model.search("  single ")
        guard case .loaded(let results)? = model.state else {
            Issue.record("Expected results")
            return
        }
        #expect(results.books.map(\.title) == ["Single File Book"])
        #expect(try #require(await transport.requests.first?.url).queryParameters["q"] == "single")
        await model.search("   ")
        #expect(model.state == nil)
        #expect(await transport.requests.count == 1)
    }

    @Test func sortsHaveNamesAndSensibleFirstDirections() {
        #expect(AudiobookshelfClient.Sort.allCases.map(\.title) == ["Title", "Author", "Recently Added", "Length"])
        #expect(AudiobookshelfClient.Sort.added.startsDescending)
        #expect(!AudiobookshelfClient.Sort.title.startsDescending)
    }

    // MARK: Authors and series

    @Test func aFilterGoesToTheServerAsKindAndBase64Id() async throws {
        let transport = FakeTransport(.json(page(["a"], total: 1)), .json(page(["b"], total: 1)))
        let byAuthor = AudiobookListModel(client: client(transport), libraryID: "lib-1", filter: .author("author-1"))
        await byAuthor.load()
        let bySeries = AudiobookListModel(client: client(transport), libraryID: "lib-1", sort: .sequence, filter: .series("series-1"))
        await bySeries.load()
        let requests = await transport.requests.compactMap(\.url)
        #expect(requests[0].queryParameters["filter"] == "authors.\(Data("author-1".utf8).base64EncodedString())")
        #expect(requests[1].queryParameters["filter"] == "series.\(Data("series-1".utf8).base64EncodedString())")
        #expect(requests[1].queryParameters["sort"] == "sequence")
        #expect(byAuthor.books.map(\.id) == ["a"])
    }

    @Test func aPlusInABase64FilterIsEscapedSoItIsntReadAsASpace() async throws {
        // "~~?" encodes to "fn4/" and ">>>" to "Pj4+": ids can contain either.
        let transport = FakeTransport(.json(page([], total: 0)))
        let model = AudiobookListModel(client: client(transport), libraryID: "lib-1", filter: .author(">>>"))
        await model.load()
        let url = try #require(await transport.requests.first?.url)
        #expect(url.absoluteString.contains("authors.Pj4%2B"))
        #expect(!url.absoluteString.contains("Pj4+"))
    }

    @Test func theSeriesListLoadsAndPages() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-series")))
        let model = AudiobookSeriesModel(client: client(transport), libraryID: "lib-1")
        await model.load()
        #expect(model.series.map(\.name) == ["Test Series"])
        #expect(model.series.first?.books.count == 2)
        #expect(!model.hasMore)
        let query = try #require(await transport.requests.first?.url).queryParameters
        #expect(query["sort"] == "name")
        #expect(query["page"] == "0")
    }

    @Test func aFailedSeriesPageWaitsForRetry() async throws {
        let one = #"{"results":[{"id":"s1","name":"A","books":[]}],"total":2}"#
        let two = #"{"results":[{"id":"s2","name":"B","books":[]}],"total":2}"#
        let transport = FakeTransport(.json(one), .json("oops", status: 500), .json(two))
        let model = AudiobookSeriesModel(client: client(transport), libraryID: "lib-1", pageSize: 1)
        await model.load()
        await model.loadMoreIfNeeded(at: model.series[0])
        #expect(model.loadMoreError != nil)
        await model.loadMoreIfNeeded(at: model.series[0])
        #expect(await transport.requests.count == 2)
        await model.loadMore()
        #expect(model.series.map(\.id) == ["s1", "s2"])
    }

    @Test func authorsComeSortedByName() async throws {
        let json = #"{"authors":[{"id":"2","name":"Zed","numBooks":1},{"id":"1","name":"Abe","numBooks":3}]}"#
        let model = AudiobookAuthorsModel(client: client(FakeTransport(.json(json))), libraryID: "lib-1")
        await model.load()
        guard case .loaded(let authors) = model.state else { Issue.record("Expected authors"); return }
        #expect(authors.map(\.name) == ["Abe", "Zed"])
        #expect(authors.first?.bookCount == 3)
    }

    @Test func aSeriesBooksFixtureKeepsItsOrder() async throws {
        let model = AudiobookListModel(
            client: client(FakeTransport(.json(try Fixture.json("abs-items-in-series")))), libraryID: "lib-1", sort: .sequence,
            filter: .series("x")
        )
        await model.load()
        #expect(model.books.map(\.title) == ["Single File Book", "Multi File Book"])
    }
}
