import Foundation
import Testing
@testable import NavidromeCore

@MainActor
struct AudiobookBookmarksTests {
    private let base = URL(string: "https://books.example.test")!
    private let item = "54c6d992-6412-4473-9158-72acaa12d853"

    private func model(_ transport: FakeTransport) -> AudiobookBookmarksModel {
        AudiobookBookmarksModel(
            client: AudiobookshelfClient(baseURL: base, auth: .apiKey("k"), deviceID: "d", transport: transport), itemID: item
        )
    }

    @Test func itLoadsOnlyThisBooksBookmarks() async throws {
        let model = model(FakeTransport(.json(try Fixture.json("abs-me"))))
        await model.load()
        #expect(model.bookmarks.allSatisfy { $0.itemID == item })
        #expect(model.bookmarks.map(\.time) == model.bookmarks.map(\.time).sorted())
    }

    @Test func addingShowsAtOnceInWholeSecondsAndReplacesTheSameSecond() async {
        let transport = FakeTransport(.json("{}"), .json("{}"))
        let model = model(transport)
        await model.add(at: 61.9, title: "A")
        await model.add(at: 61.2, title: "B")
        #expect(model.bookmarks.map(\.title) == ["B"])
        #expect(model.bookmarks.first?.time == 61)
        #expect(await transport.requests.count == 2)
    }

    @Test func aRefusedAddIsUndoneWithAMessage() async {
        let model = model(FakeTransport(.json("no", status: 500)))
        await model.add(at: 10, title: "A")
        #expect(model.bookmarks.isEmpty)
        #expect(model.errorMessage?.hasPrefix("Couldn't save the bookmark") == true)
    }

    @Test func renameAndDeleteWorkAndUndoOnFailure() async {
        let transport = FakeTransport(.json("{}"), .json("{}"), .json("no", status: 500), .json("no", status: 500))
        let model = model(transport)
        let saved = await model.add(at: 5, title: "A")
        await model.rename(saved, to: "B")
        #expect(model.bookmarks.map(\.title) == ["B"])
        await model.rename(saved, to: "C")
        #expect(model.bookmarks.map(\.title) == ["B"])
        await model.delete(saved)
        #expect(model.bookmarks.count == 1)
        #expect(model.errorMessage != nil)
    }
}
