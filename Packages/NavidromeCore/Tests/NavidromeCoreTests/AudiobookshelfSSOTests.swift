import Foundation
import Testing
@testable import NavidromeCore

struct AudiobookshelfSSOTests {
    private let base = URL(string: "https://books.example.test")!
    private let provider = "https://id.example.test/authorize?client_id=abs&state=x"
    private let cookie = "connect.sid=s%3Aabc123; Path=/; HttpOnly; Secure"
    private let pkce = AudiobookshelfSSO.PKCE(verifier: "verifier-123")

    private func startReply() -> FakeTransport.Reply {
        .json("Found", status: 302, headers: ["Location": provider, "Set-Cookie": cookie])
    }

    @Test func theChallengeIsTheSHA256OfTheVerifierAsRFC7636Shows() {
        // The example in RFC 7636, appendix B.
        let pkce = AudiobookshelfSSO.PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
        #expect(pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func freshSecretsAreLongAndDifferentEachTime() {
        let first = AudiobookshelfSSO.PKCE(), second = AudiobookshelfSSO.PKCE()
        #expect(first.verifier.count >= 43)
        #expect(first.verifier != second.verifier)
        #expect(!first.verifier.contains("=") && !first.verifier.contains("+") && !first.verifier.contains("/"))
    }

    @Test func beginningAsksTheServerAndKeepsTheCookieAndLoginPage() async throws {
        let transport = FakeTransport(startReply())
        let session = try await AudiobookshelfSSO.begin(baseURL: base, transport: transport, pkce: pkce, state: "state-1")
        #expect(session.loginPageURL.absoluteString == provider)
        #expect(session.cookieHeader.contains("connect.sid=s%3Aabc123"))
        let request = try #require(await transport.requests.first)
        let url = try #require(request.url)
        #expect(url.path == "/auth/openid")
        let query = url.queryParameters
        #expect(query["response_type"] == "code")
        #expect(query["redirect_uri"] == "bzide://oauth")
        #expect(query["state"] == "state-1")
        #expect(query["code_challenge"] == pkce.challenge)
        #expect(query["code_challenge_method"] == "S256")
        // The secret itself never goes in the first request.
        #expect(url.absoluteString.contains("verifier-123") == false)
    }

    @Test func aServerThatDoesntAllowOurReturnAddressSaysSo() async {
        let transport = FakeTransport(.json("Invalid redirect_uri", status: 400))
        await #expect(throws: AudiobookshelfError.ssoReturnAddressNotAllowed) {
            _ = try await AudiobookshelfSSO.begin(baseURL: base, transport: transport)
        }
    }

    @Test func aServerWithoutSSOIsNotAnUnexplainedFailure() async {
        let transport = FakeTransport(.json("Not Found", status: 404))
        await #expect(throws: AudiobookshelfError.httpStatus(404)) {
            _ = try await AudiobookshelfSSO.begin(baseURL: base, transport: transport)
        }
    }

    @Test func aRedirectWithoutASessionCookieFails() async {
        let transport = FakeTransport(.json("Found", status: 302, headers: ["Location": provider]))
        do {
            _ = try await AudiobookshelfSSO.begin(baseURL: base, transport: transport)
            Issue.record("Should have failed")
        } catch let error as AudiobookshelfError {
            if case .ssoFailed = error {} else { Issue.record("Expected .ssoFailed, got \(error)") }
        } catch {
            Issue.record("Unexpected \(error)")
        }
    }

    @Test func finishingTradesTheCodeAndTheSecretForTheTokens() async throws {
        let session = try await AudiobookshelfSSO.begin(baseURL: base, transport: FakeTransport(startReply()), pkce: pkce, state: "state-1")
        let transport = FakeTransport(.json(try Fixture.json("abs-login")))
        let callback = try #require(URL(string: "bzide://oauth?code=the-code&state=state-1"))
        let login = try await AudiobookshelfSSO.finish(session, callbackURL: callback, transport: transport)
        #expect(login.tokens.accessToken == "<token>")
        #expect(login.username == "tester")
        let request = try #require(await transport.requests.first)
        #expect(request.url?.path == "/auth/openid/callback")
        let query = try #require(request.url).queryParameters
        #expect(query["code"] == "the-code")
        #expect(query["state"] == "state-1")
        #expect(query["code_verifier"] == "verifier-123")
        #expect(request.value(forHTTPHeaderField: "Cookie")?.contains("connect.sid=s%3Aabc123") == true)
    }

    @Test func anAnswerForAnotherSignInIsRefusedWithoutAskingTheServer() async throws {
        let session = try await AudiobookshelfSSO.begin(baseURL: base, transport: FakeTransport(startReply()), pkce: pkce, state: "state-1")
        let transport = FakeTransport(.json(try Fixture.json("abs-login")))
        let callback = try #require(URL(string: "bzide://oauth?code=the-code&state=someone-elses"))
        await #expect(throws: (any Error).self) {
            _ = try await AudiobookshelfSSO.finish(session, callbackURL: callback, transport: transport)
        }
        #expect(await transport.requests.isEmpty)
    }

    @Test func aRefusalFromTheProviderIsShownAsItSaidIt() async throws {
        let session = try await AudiobookshelfSSO.begin(baseURL: base, transport: FakeTransport(startReply()), pkce: pkce, state: "state-1")
        let callback = try #require(URL(string: "bzide://oauth?error=access_denied&error_description=You%20may%20not%20sign%20in&state=state-1"))
        await #expect(throws: AudiobookshelfError.ssoFailed("You may not sign in")) {
            _ = try await AudiobookshelfSSO.finish(session, callbackURL: callback, transport: FakeTransport())
        }
    }

    @Test func aUserTheServerDoesntKnowIsToldToAskTheAdmin() async throws {
        let session = try await AudiobookshelfSSO.begin(baseURL: base, transport: FakeTransport(startReply()), pkce: pkce, state: "state-1")
        let callback = try #require(URL(string: "bzide://oauth?code=c&state=state-1"))
        do {
            _ = try await AudiobookshelfSSO.finish(session, callbackURL: callback, transport: FakeTransport(.json("Unauthorized", status: 401)))
            Issue.record("Should have failed")
        } catch let error as AudiobookshelfError {
            if case .ssoFailed(let message) = error { #expect(message.contains("admin")) } else { Issue.record("Got \(error)") }
        }
    }

    /// Audiobookshelf answers some refusals with a redirect to its web login page.
    private func refusedWithRedirect(to location: String) async throws -> String {
        let session = try await AudiobookshelfSSO.begin(baseURL: base, transport: FakeTransport(startReply()), pkce: pkce, state: "state-1")
        let callback = try #require(URL(string: "bzide://oauth?code=c&state=state-1"))
        do {
            _ = try await AudiobookshelfSSO.finish(
                session, callbackURL: callback, transport: FakeTransport(.json("", status: 302, headers: ["Location": location]))
            )
            Issue.record("Should have failed")
        } catch let error as AudiobookshelfError {
            if case .ssoFailed(let message) = error { return message }
            Issue.record("Got \(error)")
        }
        return ""
    }

    @Test func aRedirectedUnauthorizedMeansNoMatchingUser() async throws {
        let message = try await refusedWithRedirect(to: "/login?error=Unauthorized&autoLaunch=0")
        #expect(message.contains("no matching user"))
    }

    @Test func aRedirectedExpiredSignInIsToldToTryAgain() async throws {
        let message = try await refusedWithRedirect(to: "/login?error=No%20callback%20or%20already%20expired&autoLaunch=0")
        #expect(message.contains("took too long"))
    }

    @Test func anyOtherRedirectedRefusalShowsWhatTheServerSaid() async throws {
        let message = try await refusedWithRedirect(to: "/login?error=Something%20odd")
        #expect(message.contains("Something odd"))
    }

    @MainActor @Test func theConnectionSavesTheTokensAfterASSOSignIn() async throws {
        let store = InMemoryAudiobookshelfCredentialStore()
        let connection = AudiobookshelfConnection(
            store: store, transport: FakeTransport(),
            redirectlessTransport: FakeTransport(startReply(), .json(try Fixture.json("abs-login"))), defaults: UserDefaults(suiteName: UUID().uuidString) ?? .standard
        )
        let session = try await connection.beginSSO(address: "https://books.example.test/")
        let callback = try #require(URL(string: "bzide://oauth?code=c&state=\(session.state)"))
        try await connection.completeSSO(session, callbackURL: callback)
        #expect(connection.isConnected)
        let saved = try #require(store.load())
        #expect(saved.username == "tester")
        #expect(saved.tokens?.refreshToken == "<token>")
    }
}
