import Foundation
import Testing
@testable import NavidromeCore

@MainActor
struct AudiobookshelfConnectionTests {
    let store = InMemoryAudiobookshelfCredentialStore()
    let defaults = UserDefaults(suiteName: UUID().uuidString) ?? .standard

    func connection(_ transport: FakeTransport = FakeTransport(), store: (any AudiobookshelfCredentialStore)? = nil) -> AudiobookshelfConnection {
        AudiobookshelfConnection(store: store ?? self.store, transport: transport, defaults: defaults)
    }

    @Test func startsNotConnectedWithNothingSaved() {
        let connection = connection()
        #expect(!connection.isConnected)
        #expect(connection.client == nil)
    }

    @Test func aSavedLoginConnectsAtLaunch() {
        let saved = AudiobookshelfCredentials(baseURL: URL(string: "https://books.example.test")!, username: "tester", apiKey: "key")
        let connection = connection(store: InMemoryAudiobookshelfCredentialStore(saved))
        #expect(connection.isConnected)
        #expect(connection.credentials == saved)
        #expect(connection.client != nil)
    }

    @Test func addressesAreCheckedAndTidied() throws {
        #expect(try AudiobookshelfConnection.parse("  https://books.example.test/  ").absoluteString == "https://books.example.test")
        #expect(try AudiobookshelfConnection.parse("http://10.0.0.5:13378").port == 13378)
        for bad in ["books.example.test", "ftp://books.example.test", "", "https://"] {
            #expect(throws: AudiobookshelfError.invalidBaseURL) { try AudiobookshelfConnection.parse(bad) }
        }
    }

    @Test func inspectingSaysHowTheServerSignsPeopleIn() async throws {
        let json = #"{"serverVersion":"2.38.0","isInit":true,"authMethods":["local","openid"],"authFormData":{}}"#
        let result = try await connection(FakeTransport(.json(json))).inspect(address: "https://books.example.test")
        #expect(result.info.offersSSO)
        #expect(result.url.host() == "books.example.test")
    }

    @Test func passwordSignInSavesTheTokensAndConnects() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-login")))
        let connection = connection(transport)
        try await connection.signIn(address: "https://books.example.test", username: "tester", password: "secret")
        #expect(connection.isConnected)
        let saved = try #require(store.load())
        #expect(saved.username == "tester")
        #expect(saved.tokens?.accessToken == "<token>")
        #expect(saved.tokens?.streamToken == "<token>")
        #expect(saved.apiKey == nil)
        // This server named no default library; refreshLibraries() picks the first.
        #expect(saved.libraryID == nil)
    }

    @Test func aWrongPasswordSavesNothing() async {
        let connection = connection(FakeTransport(.json("Unauthorized", status: 401)))
        await #expect(throws: AudiobookshelfError.badCredentials) {
            try await connection.signIn(address: "https://books.example.test", username: "u", password: "wrong")
        }
        #expect(!connection.isConnected)
        #expect(store.load() == nil)
    }

    @Test func anAPIKeyIsCheckedAndItsUserLookedUp() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-me")))
        let connection = connection(transport)
        try await connection.signIn(address: "https://books.example.test", apiKey: " key-1 \n")
        let saved = try #require(store.load())
        #expect(saved.apiKey == "key-1")
        #expect(saved.tokens == nil)
        #expect(saved.username == "tester")
        #expect(await transport.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer key-1")
    }

    @Test func aBadAPIKeyIsNotSaved() async {
        let connection = connection(FakeTransport(.json("Unauthorized", status: 401)))
        await #expect(throws: AudiobookshelfError.unauthorized) {
            try await connection.signIn(address: "https://books.example.test", apiKey: "nope")
        }
        #expect(store.load() == nil)
    }

    @Test func disconnectingForgetsTheLogin() async throws {
        let connection = connection(FakeTransport(.json(try Fixture.json("abs-login"))))
        try await connection.signIn(address: "https://books.example.test", username: "tester", password: "secret")
        connection.disconnect()
        #expect(!connection.isConnected)
        #expect(connection.client == nil)
        #expect(store.load() == nil)
    }

    @Test func aRefreshedTokenIsSavedForNextLaunch() async throws {
        let first = #"{"user":{"id":"u1","username":"tester","accessToken":"a1","refreshToken":"r1","token":"legacy"}}"#
        let refreshed = #"{"user":{"id":"u1","accessToken":"a2","refreshToken":"r2"}}"#
        let transport = FakeTransport(.json(first), .json("Unauthorized", status: 401), .json(refreshed), .json(#"{"libraries":[]}"#))
        let connection = connection(transport)
        try await connection.signIn(address: "https://books.example.test", username: "tester", password: "secret")
        _ = try await connection.client?.libraries()
        // The save hops to the main actor; give it a turn.
        await Task.yield()
        await Task.yield()
        let saved = try #require(store.load())
        #expect(saved.tokens == AudiobookshelfTokens(accessToken: "a2", refreshToken: "r2", streamToken: "legacy"))
        #expect(connection.credentials?.tokens?.accessToken == "a2")
    }

    @Test func theLibraryChoiceKeepsAnExistingOneAndFallsBackToTheFirst() async throws {
        let saved = AudiobookshelfCredentials(baseURL: URL(string: "https://books.example.test")!, username: "t", apiKey: "k", libraryID: "gone")
        let json = #"{"libraries":[{"id":"l1","name":"Books","mediaType":"book"},{"id":"l2","name":"More","mediaType":"book"}]}"#
        let connection = connection(FakeTransport(.json(json), .json(json)), store: InMemoryAudiobookshelfCredentialStore(saved))
        try await connection.refreshLibraries()
        #expect(connection.libraries.map(\.id) == ["l1", "l2"])
        #expect(connection.credentials?.libraryID == "l1")
        try connection.selectLibrary("l2")
        try await connection.refreshLibraries()
        #expect(connection.credentials?.libraryID == "l2")
    }

    @Test func theDeviceIDIsMadeOnceAndKept() {
        let connection = connection()
        let first = connection.deviceID
        #expect(!first.isEmpty)
        #expect(connection.deviceID == first)
    }
}
