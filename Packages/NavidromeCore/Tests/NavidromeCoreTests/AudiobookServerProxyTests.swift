import Foundation
import Testing
@testable import NavidromeCore

@MainActor
struct AudiobookServerProxyTests {
    private let base = URL(string: "https://books.example.test")!
    private let track = AudioTrack(index: 1, startOffset: 0, duration: 10, contentPath: "/api/items/abc/file/7")

    @Test func withNoClientEveryCallFailsAsNotSignedIn() async {
        let proxy = AudiobookServerProxy()
        #expect(proxy.streamURL(for: track) == nil)
        #expect(await proxy.streamAuthorizationHeader() == "")
        await #expect(throws: AudiobookshelfError.unauthorized) { _ = try await proxy.startPlaying("x", clientVersion: "1") }
        await #expect(throws: AudiobookshelfError.unauthorized) {
            try await proxy.sync(session: "s", currentTime: 1, timeListened: 1, duration: 2)
        }
    }

    @Test func itFollowsTheCurrentClient() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-play")))
        let proxy = AudiobookServerProxy()
        proxy.use(AudiobookshelfClient(baseURL: base, auth: .apiKey("key-1"), deviceID: "d", transport: transport))
        #expect(proxy.streamURL(for: track)?.absoluteString == "https://books.example.test/api/items/abc/file/7")
        #expect(await proxy.streamAuthorizationHeader() == "Bearer key-1")
        let session = try await proxy.startPlaying("item-2", clientVersion: "1")
        #expect(session.title == "Multi File Book")

        proxy.use(AudiobookshelfClient(baseURL: URL(string: "https://other.example.test")!, auth: .apiKey("key-2"), deviceID: "d", transport: transport))
        #expect(proxy.streamURL(for: track)?.host() == "other.example.test")
        proxy.use(nil)
        #expect(proxy.streamURL(for: track) == nil)
    }

    @Test func theConnectionKeepsItCurrent() async throws {
        let connection = AudiobookshelfConnection(
            store: InMemoryAudiobookshelfCredentialStore(), transport: FakeTransport(.json(try Fixture.json("abs-login"))),
            defaults: UserDefaults(suiteName: UUID().uuidString) ?? .standard
        )
        #expect(connection.server.streamURL(for: track) == nil)
        try await connection.signIn(address: "https://books.example.test", username: "tester", password: "secret")
        #expect(connection.server.streamURL(for: track)?.host() == "books.example.test")
        var disconnected = false
        connection.onDisconnect = { disconnected = true }
        connection.disconnect()
        #expect(disconnected)
        #expect(connection.server.streamURL(for: track) == nil)
    }

    @Test func aBookScreenLoadsItsBookAndKeepsItIfARefreshFails() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-item-single")), .json("oops", status: 500))
        let model = AudiobookDetailModel(client: AudiobookshelfClient(baseURL: base, auth: .apiKey("k"), deviceID: "d", transport: transport), itemID: "item-1")
        #expect(model.book == nil)
        await model.load()
        #expect(model.book?.title == "Single File Book")
        await model.load()
        #expect(model.book?.chapters.count == 3)
    }

    @Test func aBookThatCantBeLoadedShowsTheSavedCopy() async {
        let saved = Book(id: "x", title: "Saved")
        let model = AudiobookDetailModel(
            client: AudiobookshelfClient(baseURL: base, auth: .apiKey("k"), deviceID: "d", transport: FakeTransport(.failure(.notConnectedToInternet))),
            itemID: "x", offlineCopy: { saved }
        )
        await model.load()
        #expect(model.book?.title == "Saved")
        #expect(model.isOffline)
    }

    @Test func aBookThatCantBeLoadedIsAnError() async {
        let model = AudiobookDetailModel(
            client: AudiobookshelfClient(baseURL: base, auth: .apiKey("k"), deviceID: "d", transport: FakeTransport(.json("nope", status: 404))), itemID: "x"
        )
        await model.load()
        if case .failed = model.state {} else { Issue.record("Expected a failure") }
    }
}
