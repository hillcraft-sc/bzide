import Foundation
import Synchronization
import Testing
@testable import NavidromeCore

/// Collects the tokens a client reports after a refresh.
private final class TokenLog: Sendable {
    private let saved = Mutex<[AudiobookshelfTokens]>([])
    func add(_ tokens: AudiobookshelfTokens) { saved.withLock { $0.append(tokens) } }
    var all: [AudiobookshelfTokens] { saved.withLock { $0 } }
}

struct AudiobookshelfClientTests {
    private let base = URL(string: "https://books.example.test")!
    private let tokens = AudiobookshelfTokens(accessToken: "access-1", refreshToken: "refresh-1")

    private func client(
        _ transport: FakeTransport, auth: AudiobookshelfAuth? = nil, baseURL: URL? = nil, log: TokenLog? = nil
    ) -> AudiobookshelfClient {
        var onChange: (@Sendable (AudiobookshelfTokens) -> Void)?
        if let log { onChange = { tokens in log.add(tokens) } }
        return AudiobookshelfClient(
            baseURL: baseURL ?? base, auth: auth ?? .tokens(tokens), deviceID: "device-1", transport: transport,
            onTokensChanged: onChange
        )
    }

    private func body(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: Before signing in

    @Test func serverInfoSaysWhetherSSOIsOffered() async throws {
        let sso = FakeTransport(.json(#"{"serverVersion":"2.38.0","isInit":true,"authMethods":["local","openid"],"authFormData":{"authOpenIDButtonText":"Sign in with SSO"}}"#))
        let info = try await AudiobookshelfClient.serverInfo(at: base, transport: sso)
        #expect(info.version == "2.38.0")
        #expect(info.offersSSO)
        #expect(info.openIDButtonText == "Sign in with SSO")

        let plain = FakeTransport(.json(#"{"serverVersion":"2.38.0","isInit":true,"authMethods":["local"],"authFormData":{"authLoginCustomMessage":""}}"#))
        let local = try await AudiobookshelfClient.serverInfo(at: base, transport: plain)
        #expect(!local.offersSSO)
        #expect(local.openIDButtonText == nil)
    }

    @Test func theSignInMethodsFollowWhatTheServerSays() async throws {
        func info(_ json: String) async throws -> AudiobookshelfServerInfo {
            try await AudiobookshelfClient.serverInfo(at: base, transport: FakeTransport(.json(json)))
        }
        let both = try await info(#"{"serverVersion":"2.38.0","isInit":true,"authMethods":["local","openid"]}"#)
        #expect(both.allowsPassword && both.offersSSO)
        let passwordOnly = try await info(#"{"serverVersion":"2.38.0","isInit":true,"authMethods":["local"]}"#)
        #expect(passwordOnly.allowsPassword && !passwordOnly.offersSSO)
        let ssoOnly = try await info(#"{"serverVersion":"2.38.0","isInit":true,"authMethods":["openid"]}"#)
        #expect(!ssoOnly.allowsPassword && ssoOnly.offersSSO)
        // Older servers don't say; they only had passwords.
        let older = try await info(#"{"serverVersion":"2.7.0","isInit":true}"#)
        #expect(older.allowsPassword && !older.offersSSO)
    }

    @Test func loginReadsTheTokensAndAsksForThem() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-login")))
        let login = try await AudiobookshelfClient.login(baseURL: base, username: "tester", password: "secret", transport: transport)
        #expect(login.tokens.accessToken == "<token>")
        #expect(login.tokens.refreshToken == "<token>")
        #expect(login.username == "tester")
        #expect(login.serverVersion == "2.38.0")
        let request = try #require(await transport.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/login")
        #expect(request.value(forHTTPHeaderField: "x-return-tokens") == "true")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let sent = try body(request)
        #expect(sent["username"] as? String == "tester")
        #expect(sent["password"] as? String == "secret")
    }

    @Test func aServerWithoutRefreshTokensStillLogsIn() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-login-legacy")))
        let login = try await AudiobookshelfClient.login(baseURL: base, username: "u", password: "p", transport: transport)
        #expect(login.tokens.accessToken == "<token>")
        #expect(login.tokens.refreshToken == nil)
    }

    @Test func aWrongPasswordIsSaidSo() async {
        let transport = FakeTransport(.json("Unauthorized", status: 401))
        await #expect(throws: AudiobookshelfError.badCredentials) {
            _ = try await AudiobookshelfClient.login(baseURL: base, username: "u", password: "wrong", transport: transport)
        }
    }

    // MARK: Browsing

    @Test func onlyBookLibrariesAreListed() async throws {
        let json = #"{"libraries":[{"id":"l1","name":"Books","mediaType":"book"},{"id":"l2","name":"Shows","mediaType":"podcast"}]}"#
        let libraries = try await client(FakeTransport(.json(json))).libraries()
        #expect(libraries == [AudiobookLibrary(id: "l1", name: "Books")])
    }

    @Test func booksComeInPagesWithTheirDetails() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-items")))
        let page = try await client(transport).books(in: "lib-1", page: 0, limit: 50, sort: .added, descending: true)
        #expect(page.total == 2)
        #expect(Set(page.books.map(\.title)) == ["Single File Book", "Multi File Book"])
        let single = try #require(page.books.first { $0.title == "Single File Book" })
        #expect(single.author == "Test Author")
        #expect(single.duration == 60)
        #expect(single.narrator == nil)
        #expect(single.series == nil)
        #expect(!single.hasCover)
        let url = try #require(await transport.requests.first?.url)
        #expect(url.path == "/api/libraries/lib-1/items")
        #expect(url.queryParameters["sort"] == "addedAt")
        #expect(url.queryParameters["desc"] == "1")
        #expect(url.queryParameters["page"] == "0")
        #expect(url.queryParameters["minified"] == "1")
    }

    @Test func shelvesKeepOnlyBookShelves() async throws {
        let shelves = try await client(FakeTransport(.json(try Fixture.json("abs-personalized")))).shelves(in: "lib-1")
        #expect(shelves.map(\.id) == ["continue-listening", "recently-added", "discover"])
        #expect(shelves.first?.label == "Continue Listening")
        #expect(shelves.first?.books.count == 1)
    }

    @Test func searchFindsBooksAndAuthors() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-search")))
        let results = try await client(transport).search("single", in: "lib-1")
        #expect(results.books.map(\.title) == ["Single File Book"])
        #expect(results.authors.isEmpty)
        #expect(try #require(await transport.requests.first?.url).queryParameters["q"] == "single")
    }

    @Test func authorsKnowTheirBookCount() async throws {
        let authors = try await client(FakeTransport(.json(try Fixture.json("abs-authors")))).authors(in: "lib-1")
        #expect(authors.map(\.name) == ["Test Author"])
        #expect(authors.first?.bookCount == 2)
    }

    @Test func aSingleFileBookHasChaptersInOneTrack() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-item-single")))
        let book = try await client(transport).book("item-1")
        #expect(book.title == "Single File Book")
        #expect(book.authors == ["Test Author"])
        #expect(book.duration == 60)
        #expect(book.chapters.map(\.title) == ["Chapter One", "Chapter Two", "Chapter Three"])
        #expect(book.chapters.map(\.start) == [0, 20, 40])
        #expect(book.tracks.count == 1)
        #expect(book.tracks.first?.mimeType == "audio/mp4")
        #expect(book.tracks.first?.contentPath.hasSuffix("/file/249") == true)
        #expect(book.progress == nil)
        let url = try #require(await transport.requests.first?.url)
        #expect(url.queryParameters["expanded"] == "1")
        #expect(url.queryParameters["include"] == "progress")
    }

    @Test func aMultiFileBookHasATrackPerFileWithOffsets() async throws {
        let book = try await client(FakeTransport(.json(try Fixture.json("abs-item-multi")))).book("item-2")
        #expect(book.tracks.map(\.index) == [1, 2, 3])
        #expect(book.tracks.map(\.startOffset) == [0, 15, 30])
        #expect(book.tracks.map(\.duration) == [15, 15, 15])
        #expect(book.duration == 45)
    }

    @Test func brokenItemsAreSkippedAndOddTypesTolerated() async throws {
        let json = """
        {"results":[
          {"media":{"metadata":{"title":"No id"}}},
          {"id":"ok","addedAt":"1796569572222","media":{"duration":"61.5","coverPath":"/x/cover.jpg","metadata":{"title":"Fine","authorName":null,"seriesName":""}}}
        ],"total":"2"}
        """
        let page = try await client(FakeTransport(.json(json))).books(in: "lib-1")
        #expect(page.books.map(\.id) == ["ok"])
        #expect(page.books.first?.duration == 61.5)
        #expect(page.books.first?.hasCover == true)
        #expect(page.books.first?.author == nil)
        #expect(page.books.first?.addedAt != nil)
        #expect(page.total == 2)
    }

    // MARK: Listening

    @Test func startingToListenOpensASessionForDirectPlay() async throws {
        let transport = FakeTransport(.json(try Fixture.json("abs-play")))
        let session = try await client(transport).startPlaying("item-2", clientVersion: "1.2")
        #expect(!session.id.isEmpty)
        #expect(session.title == "Multi File Book")
        #expect(session.author == "Test Author")
        #expect(session.tracks.count == 3)
        #expect(session.chapters.count == 3)
        #expect(session.currentTime == 0)
        #expect(session.duration == 45)
        let request = try #require(await transport.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/api/items/item-2/play")
        let sent = try body(request)
        #expect(sent["forceDirectPlay"] as? Bool == true)
        #expect((sent["supportedMimeTypes"] as? [String])?.contains("audio/mp4") == true)
        let device = try #require(sent["deviceInfo"] as? [String: Any])
        #expect(device["deviceId"] as? String == "device-1")
        #expect(device["clientName"] as? String == "Bzide")
        #expect(device["clientVersion"] as? String == "1.2")
    }

    @Test func syncAndCloseReportThePosition() async throws {
        let transport = FakeTransport(.json("OK"), .json("OK"))
        let client = client(transport)
        try await client.sync(session: "s1", currentTime: 20.5, timeListened: 20, duration: 45)
        try await client.close(session: "s1", currentTime: 22, timeListened: 2, duration: 45)
        let requests = await transport.requests
        #expect(requests.map { $0.url?.path } == ["/api/session/s1/sync", "/api/session/s1/close"])
        let first = try body(requests[0])
        #expect(first["currentTime"] as? Double == 20.5)
        #expect(first["timeListened"] as? Double == 20)
        #expect(first["duration"] as? Double == 45)
    }

    @Test func syncingAClosedSessionIsNotFound() async {
        let client = client(FakeTransport(.json("Not Found", status: 404)))
        await #expect(throws: AudiobookshelfError.notFound) {
            try await client.sync(session: "gone", currentTime: 1, timeListened: 1, duration: 10)
        }
    }

    @Test func progressIsReadWithItsLastUpdate() async throws {
        let progress = try #require(try await client(FakeTransport(.json(try Fixture.json("abs-progress")))).progress(of: "item-2"))
        #expect(progress.currentTime == 30)
        #expect(progress.duration == 45)
        #expect(progress.isFinished == false)
        #expect(progress.lastUpdate != nil)
        // The server's own fraction can lag behind the position; this one doesn't.
        #expect(abs(progress.fraction - 30.0 / 45.0) < 0.0001)
    }

    @Test func noProgressYetIsNil() async throws {
        let none = try await client(FakeTransport(.json("Not Found", status: 404))).progress(of: "item-1")
        #expect(none == nil)
    }

    @Test func theUsersProgressAndBookmarksComeTogether() async throws {
        let me = try await client(FakeTransport(.json(try Fixture.json("abs-me")))).me()
        #expect(me.progress.count == 1)
        #expect(me.bookmarks.map(\.title) == ["Renamed"])
        #expect(me.bookmarks.first?.time == 12)
    }

    @Test func offlineListeningIsSentAsALocalSession() async throws {
        let transport = FakeTransport(.json("OK"))
        let session = OfflineListeningSession(
            id: "local-1", itemID: "item-2", title: "Multi File Book", author: "Test Author", duration: 45,
            startTime: 30, currentTime: 40, timeListened: 10,
            startedAt: Date(timeIntervalSince1970: 1_796_569_000), endedAt: Date(timeIntervalSince1970: 1_796_569_100)
        )
        try await client(transport).uploadOfflineSession(session, clientVersion: "1.2")
        let request = try #require(await transport.requests.first)
        #expect(request.url?.path == "/api/session/local")
        let sent = try body(request)
        #expect(sent["id"] as? String == "local-1")
        #expect(sent["libraryItemId"] as? String == "item-2")
        #expect(sent["currentTime"] as? Double == 40)
        #expect(sent["timeListening"] as? Double == 10)
        #expect(sent["startedAt"] as? Int == 1_796_569_000_000)
        #expect(sent["mediaType"] as? String == "book")
    }

    // MARK: Bookmarks

    @Test func bookmarksAreAddedRenamedAndDeletedByTime() async throws {
        let transport = FakeTransport(.json("{}"), .json("{}"), .json("OK"))
        let client = client(transport)
        try await client.addBookmark(itemID: "item-2", time: 12, title: "Here")
        try await client.renameBookmark(itemID: "item-2", time: 12, title: "There")
        try await client.deleteBookmark(itemID: "item-2", time: 12)
        let requests = await transport.requests
        #expect(requests.map(\.httpMethod) == ["POST", "PATCH", "DELETE"])
        #expect(requests.map { $0.url?.path } == ["/api/me/item/item-2/bookmark", "/api/me/item/item-2/bookmark", "/api/me/item/item-2/bookmark/12"])
        #expect(try body(requests[0])["title"] as? String == "Here")
        #expect(try body(requests[1])["title"] as? String == "There")
    }

    // MARK: Credentials

    @Test func requestsCarryTheTokenInAHeaderNeverTheURL() async throws {
        let transport = FakeTransport(.json(#"{"libraries":[]}"#))
        _ = try await client(transport).libraries()
        let request = try #require(await transport.requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access-1")
        #expect(request.url?.absoluteString.contains("access-1") == false)
        #expect(request.url?.query == nil)
    }

    @Test func audioRequestsUseTheTokenThatDoesNotExpire() async {
        let withLegacy = AudiobookshelfTokens(accessToken: "access-1", refreshToken: "refresh-1", streamToken: "legacy-1")
        #expect(await client(FakeTransport(), auth: .tokens(withLegacy)).streamAuthorizationHeader() == "Bearer legacy-1")
        #expect(await client(FakeTransport()).streamAuthorizationHeader() == "Bearer access-1")
        #expect(await client(FakeTransport(), auth: .apiKey("key-9")).streamAuthorizationHeader() == "Bearer key-9")
    }

    @Test func aRefreshKeepsTheStreamToken() async throws {
        let refreshed = #"{"user":{"id":"u1","accessToken":"access-2","refreshToken":"refresh-2"}}"#
        let transport = FakeTransport(.json("Unauthorized", status: 401), .json(refreshed), .json(#"{"libraries":[]}"#))
        let start = AudiobookshelfTokens(accessToken: "access-1", refreshToken: "refresh-1", streamToken: "legacy-1")
        let client = client(transport, auth: .tokens(start))
        _ = try await client.libraries()
        #expect(await client.streamAuthorizationHeader() == "Bearer legacy-1")
    }

    @Test func anAPIKeyIsSentTheSameWay() async throws {
        let transport = FakeTransport(.json(#"{"libraries":[]}"#))
        let client = client(transport, auth: .apiKey("key-123"))
        _ = try await client.libraries()
        #expect(await transport.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer key-123")
        #expect(await client.authorizationHeader() == "Bearer key-123")
    }

    @Test func aTurnedDownTokenIsRefreshedOnceAndTheRequestRepeated() async throws {
        let refreshed = #"{"user":{"id":"u1","username":"tester","accessToken":"access-2","refreshToken":"refresh-2"}}"#
        let transport = FakeTransport(.json("Unauthorized", status: 401), .json(refreshed), .json(#"{"libraries":[]}"#))
        let log = TokenLog()
        let client = client(transport, log: log)
        _ = try await client.libraries()
        let requests = await transport.requests
        #expect(requests.map { $0.url?.path } == ["/api/libraries", "/auth/refresh", "/api/libraries"])
        #expect(requests[1].httpMethod == "POST")
        #expect(requests[1].value(forHTTPHeaderField: "x-refresh-token") == "refresh-1")
        #expect(requests[1].value(forHTTPHeaderField: "x-return-tokens") == "true")
        #expect(requests[2].value(forHTTPHeaderField: "Authorization") == "Bearer access-2")
        #expect(log.all == [AudiobookshelfTokens(accessToken: "access-2", refreshToken: "refresh-2")])
        #expect(await client.authorizationHeader() == "Bearer access-2")
    }

    @Test func aRefreshTokenTheServerTurnsDownMeansSigningInAgain() async {
        let transport = FakeTransport(.json("Unauthorized", status: 401), .json("Unauthorized", status: 401))
        let client = client(transport)
        await #expect(throws: AudiobookshelfError.unauthorized) { _ = try await client.libraries() }
    }

    @Test func anAPIKeyTurnedDownIsNotRefreshed() async {
        let transport = FakeTransport(.json("Unauthorized", status: 401))
        let client = client(transport, auth: .apiKey("old"))
        await #expect(throws: AudiobookshelfError.unauthorized) { _ = try await client.libraries() }
        #expect(await transport.requests.count == 1)
    }

    // MARK: Addresses and errors

    @Test func addressesCarryNoCredentialsAndKeepAServerPath() async throws {
        let client = client(FakeTransport(), baseURL: URL(string: "https://example.test/audiobookshelf/")!)
        let track = AudioTrack(index: 1, startOffset: 0, duration: 10, contentPath: "/api/items/abc/file/7")
        #expect(client.streamURL(for: track)?.absoluteString == "https://example.test/audiobookshelf/api/items/abc/file/7")
        #expect(client.coverURL(for: "abc", width: 300)?.absoluteString == "https://example.test/audiobookshelf/api/items/abc/cover?format=jpeg&width=300")
        #expect(client.downloadURL(itemID: "abc", fileID: "7")?.path == "/audiobookshelf/api/items/abc/file/7/download")
    }

    @Test func requestsGoUnderAServerPath() async throws {
        let transport = FakeTransport(.json(#"{"libraries":[]}"#))
        _ = try await client(transport, baseURL: URL(string: "https://example.test/audiobookshelf")!).libraries()
        #expect(await transport.requests.first?.url?.path == "/audiobookshelf/api/libraries")
    }

    @Test func networkFailuresAndOddAnswersAreTyped() async {
        await #expect(throws: AudiobookshelfError.network(.notConnectedToInternet)) {
            _ = try await client(FakeTransport(.failure(.notConnectedToInternet))).libraries()
        }
        await #expect(throws: AudiobookshelfError.httpStatus(500)) {
            _ = try await client(FakeTransport(.json("oops", status: 500))).libraries()
        }
        await #expect(throws: AudiobookshelfError.tooManyRequests) {
            _ = try await client(FakeTransport(.json("slow down", status: 429))).libraries()
        }
        do {
            _ = try await client(FakeTransport(.json("not json"))).libraries()
            Issue.record("An unreadable answer should throw")
        } catch let error as AudiobookshelfError {
            if case .decoding = error {} else { Issue.record("Expected .decoding, got \(error)") }
        } catch {
            Issue.record("Expected an AudiobookshelfError, got \(error)")
        }
    }
}
