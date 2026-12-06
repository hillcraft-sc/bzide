import Foundation
import Testing
@testable import NavidromeCore

struct BookRequestFinderTests {
    private let dune = BookSummary(id: "b1", title: "Dune", author: "Frank Herbert")
    private let duneMessiah = BookSummary(id: "b2", title: "Dune Messiah", author: "Frank Herbert")
    private let thief = BookSummary(id: "b3", title: "The Book Thief", author: "Markus Zusak")

    private actor Calls {
        var searches: [String] = []
        func add(_ query: String) { searches.append(query) }
    }

    private func finder(
        results: [BookSummary], current: BookSummary? = nil, delay: Duration = .zero, calls: Calls = Calls(), deadline: Duration = .seconds(4)
    ) -> BookRequestFinder {
        BookRequestFinder(
            sources: .init(
                search: { query in
                    await calls.add(query)
                    try await Task.sleep(for: delay)
                    return BookSearchResults(books: results, authors: [])
                },
                current: { current }
            ),
            deadline: deadline
        )
    }

    @Test func aTitleIsSearchedForAndAnExactMatchComesFirst() async {
        let found = await finder(results: [duneMessiah, dune]).find("Dune")
        #expect(found.map(\.id) == ["b1", "b2"])
    }

    @Test func theAppAndTheWordAudiobookAreTakenOutOfTheSearch() async {
        let calls = Calls()
        _ = await finder(results: [dune], calls: calls).find("the audiobook Dune in Bzide")
        _ = await finder(results: [dune], calls: calls).find("Dune audiobook")
        #expect(await calls.searches == ["Dune", "Dune"])
    }

    @Test func aTitleWithTheWordBookKeepsIt() async {
        let calls = Calls()
        let found = await finder(results: [thief], calls: calls).find("The Book Thief")
        #expect(await calls.searches == ["The Book Thief"])
        #expect(found.map(\.id) == ["b3"])
    }

    @Test func nothingNamedCarriesOnWithTheCurrentBook() async {
        let calls = Calls()
        for query in ["my audiobook", "continue my audiobook", "my book", "audiobook", "my audiobook in Bzide"] {
            let found = await finder(results: [dune], current: duneMessiah, calls: calls).find(query)
            #expect(found.map(\.id) == ["b2"], "\(query)")
        }
        #expect(await calls.searches.isEmpty)
    }

    @Test func nothingToCarryOnWithGivesNothing() async {
        #expect(await finder(results: [dune]).find("my audiobook").isEmpty)
    }

    @Test func aSlowServerGivesNothingInsteadOfWaiting() async {
        let found = await finder(results: [dune], delay: .seconds(5), deadline: .milliseconds(50)).find("Dune")
        #expect(found.isEmpty)
    }

    @Test func parsingSaysWhetherBooksWereNamed() {
        #expect(BookRequestFinder.parse("play the audiobook Dune") == .init(text: "Dune", namesBooks: true))
        #expect(BookRequestFinder.parse("Dune") == .init(text: "Dune", namesBooks: false))
        #expect(BookRequestFinder.parse("my book") == .init(text: "", namesBooks: true))
        #expect(BookRequestFinder.parse("The Book Thief") == .init(text: "The Book Thief", namesBooks: false))
    }

    @Test func anExactTitleBeatsMusicOfALikeName() {
        #expect(BookRequestFinder.isExactMatch(dune, for: "dune in Bzide"))
        #expect(!BookRequestFinder.isExactMatch(duneMessiah, for: "Dune"))
        #expect(!BookRequestFinder.isExactMatch(dune, for: "my audiobook"))
    }
}
