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

    // MARK: Without a connection

    private func model(_ transport: FakeTransport, outbox: BookmarkOutbox, item: String = "it") -> AudiobookBookmarksModel {
        AudiobookBookmarksModel(
            client: AudiobookshelfClient(baseURL: base, auth: .apiKey("k"), deviceID: "d", transport: transport), itemID: item, outbox: outbox
        )
    }

    @Test func aBookmarkMadeOfflineStaysAndShowsAsWaiting() async {
        let outbox = BookmarkOutbox()
        let model = model(FakeTransport(.failure(.notConnectedToInternet)), outbox: outbox)
        let made = await model.add(at: 61.4, title: "Offline")
        #expect(model.bookmarks.map(\.title) == ["Offline"])
        #expect(model.isWaiting(made))
        #expect(model.errorMessage == nil)
        #expect(outbox.items.count == 1)
    }

    @Test func waitingBookmarksAreSentWhenTheBookIsNextLoaded() async throws {
        let outbox = BookmarkOutbox()
        let offline = model(FakeTransport(.failure(.notConnectedToInternet)), outbox: outbox)
        await offline.add(at: 5, title: "Made offline")

        let me = #"{"mediaProgress":[],"bookmarks":[{"libraryItemId":"it","time":5,"title":"Made offline"}]}"#
        let transport = FakeTransport(.json("{}"), .json(me))
        let online = model(transport, outbox: outbox)
        await online.load()
        #expect(outbox.items.isEmpty)
        #expect(online.bookmarks.map(\.title) == ["Made offline"])
        #expect(!online.isWaiting(try #require(online.bookmarks.first)))
        let requests = await transport.requests
        #expect(requests.first?.url?.path == "/api/me/item/it/bookmark")
        #expect(requests.first?.httpMethod == "POST")
    }

    @Test func aFlushStopsAtAConnectionProblemAndDropsARefusedBookmark() async throws {
        let outbox = BookmarkOutbox()
        outbox.add(PendingBookmark(itemID: "a", time: 1, title: "refused", createdAt: Date(timeIntervalSince1970: 1)))
        outbox.add(PendingBookmark(itemID: "a", time: 2, title: "fine", createdAt: Date(timeIntervalSince1970: 2)))
        outbox.add(PendingBookmark(itemID: "a", time: 3, title: "no signal", createdAt: Date(timeIntervalSince1970: 3)))
        outbox.add(PendingBookmark(itemID: "a", time: 4, title: "later", createdAt: Date(timeIntervalSince1970: 4)))
        let transport = FakeTransport(.json("no", status: 400), .json("{}"), .failure(.networkConnectionLost))
        let sent = await outbox.flush(using: AudiobookshelfClient(baseURL: base, auth: .apiKey("k"), deviceID: "d", transport: transport))
        #expect(sent == 1)
        #expect(outbox.items.map(\.title) == ["no signal", "later"])
    }

    @Test func aWaitingBookmarkIsRenamedAndDeletedOnTheDeviceAlone() async throws {
        let outbox = BookmarkOutbox()
        let transport = FakeTransport(.failure(.notConnectedToInternet))
        let model = model(transport, outbox: outbox)
        let made = await model.add(at: 9, title: "A")
        await model.rename(made, to: "B")
        #expect(model.bookmarks.map(\.title) == ["B"])
        await model.delete(made)
        #expect(model.bookmarks.isEmpty)
        #expect(outbox.items.isEmpty)
        #expect(await transport.requests.count == 1)
    }

    @Test func waitingBookmarksSurviveARelaunchAndAreForgottenOnDisconnect() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        let first = BookmarkOutbox(fileURL: file)
        first.add(PendingBookmark(itemID: "a", time: 7, title: "Kept"))
        // The save happens in the background.
        for _ in 0..<50 where !FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
            try await Task.sleep(for: .milliseconds(20))
        }
        let second = BookmarkOutbox(fileURL: file)
        #expect(second.items.map(\.title) == ["Kept"])
        second.removeAll()
        #expect(second.items.isEmpty)
    }
}
