import CryptoKit
import Foundation

/// A sign-in in progress with a server's single sign-on (OpenID Connect).
///
/// Audiobookshelf does the OpenID Connect itself, with whatever identity
/// provider its admin set up (authentik, Keycloak, Google, ...): Bzide never
/// talks to the provider, and nothing here is specific to one. The steps:
/// 1. `AudiobookshelfSSO.begin` asks the server to start, and learns where the
///    provider's login page is. The server keeps the sign-in in a session cookie,
///    which is held here, not in any shared store.
/// 2. The app shows that page (the system's sign-in sheet).
/// 3. The provider sends the user back through the server to Bzide's return
///    address with a code; `finish` trades the code (with the secret only this
///    app knows, PKCE) for the user's tokens.
public struct AudiobookshelfSSOSession: Sendable, Equatable {
    public let serverURL: URL
    /// The provider's login page, to show to the user.
    public let loginPageURL: URL
    let state: String
    let codeVerifier: String
    let cookieHeader: String
}

public enum AudiobookshelfSSO {
    /// Where the server sends the user back to. The server's admin has to list
    /// it under "Allowed Mobile Redirect URIs" (the server's settings); the
    /// identity provider doesn't need to know it.
    public static let redirectURI = "bzide://oauth"
    public static let callbackScheme = "bzide"

    /// Starts a sign-in. `transport` must not follow redirects
    /// (`URLSessionTransport.noRedirectSession`).
    public static func begin(
        baseURL: URL, transport: any HTTPTransport, pkce: PKCE = PKCE(), state: String = randomToken()
    ) async throws -> AudiobookshelfSSOSession {
        guard let url = AudiobookshelfClient.url(baseURL, path: "/auth/openid", query: [
            "response_type": "code", "redirect_uri": redirectURI, "state": state,
            "code_challenge": pkce.challenge, "code_challenge_method": "S256",
        ]) else { throw AudiobookshelfError.invalidBaseURL }

        let (body, response) = try await send(URLRequest(url: url), over: transport)
        switch response.statusCode {
        case 301, 302, 303, 307, 308:
            break
        case 400 where String(decoding: body, as: UTF8.self).contains("redirect_uri"):
            throw AudiobookshelfError.ssoReturnAddressNotAllowed
        default:
            throw AudiobookshelfError.httpStatus(response.statusCode)
        }
        guard let location = response.value(forHTTPHeaderField: "Location"), let loginPage = URL(string: location, relativeTo: baseURL)?.absoluteURL,
              loginPage.scheme == "https" || loginPage.scheme == "http" else {
            throw AudiobookshelfError.ssoFailed("The server didn't say where to sign in. Is single sign-on set up on it?")
        }
        let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, pair in
            if let key = pair.key as? String, let value = pair.value as? String { result[key] = value }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: url)
        guard !cookies.isEmpty else {
            throw AudiobookshelfError.ssoFailed("The server didn't start a sign-in session.")
        }
        return AudiobookshelfSSOSession(
            serverURL: baseURL, loginPageURL: loginPage, state: state, codeVerifier: pkce.verifier,
            cookieHeader: cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
        )
    }

    /// Finishes a sign-in with the address the provider sent the user back to.
    /// `transport` must not follow redirects: some servers answer a refusal
    /// with a redirect to their web login page (`/login?error=...`) instead of
    /// an error status, which would otherwise come back as an unreadable page.
    public static func finish(
        _ session: AudiobookshelfSSOSession, callbackURL: URL, transport: any HTTPTransport
    ) async throws -> AudiobookshelfLogin {
        let items = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = value("error") {
            throw AudiobookshelfError.ssoFailed(value("error_description") ?? "The sign-in was refused (\(error)).")
        }
        // The state ties this answer to the sign-in this app started.
        guard value("state") == session.state, let code = value("code"), !code.isEmpty else {
            throw AudiobookshelfError.ssoFailed("The sign-in answer didn't match the one Bzide asked for. Try again.")
        }
        guard let url = AudiobookshelfClient.url(session.serverURL, path: "/auth/openid/callback", query: [
            "code": code, "state": session.state, "code_verifier": session.codeVerifier,
        ]) else { throw AudiobookshelfError.invalidBaseURL }
        var request = URLRequest(url: url)
        request.setValue(session.cookieHeader, forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("true", forHTTPHeaderField: "x-return-tokens")

        let (body, response) = try await send(request, over: transport)
        switch response.statusCode {
        case 200..<300:
            return try AudiobookshelfClient.loginResult(from: body)
        case 301, 302, 303, 307, 308:
            throw refusal(response.value(forHTTPHeaderField: "Location"))
        case 400:
            throw AudiobookshelfError.ssoFailed("The sign-in took too long or was already used. Try again.")
        case 401:
            throw noMatchingUser
        default:
            throw AudiobookshelfError.httpStatus(response.statusCode)
        }
    }

    private static let noMatchingUser = AudiobookshelfError.ssoFailed(
        "Your identity provider signed you in, but Audiobookshelf has no matching user for you. Ask the server's admin."
    )

    /// What a redirect to the server's login page says went wrong (its `error`).
    private static func refusal(_ location: String?) -> AudiobookshelfError {
        let message = location.flatMap { URLComponents(string: $0)?.queryItems?.first { $0.name == "error" }?.value }
        switch message {
        case "Unauthorized": return noMatchingUser
        case "No callback or already expired": return .ssoFailed("The sign-in took too long or was already used. Try again.")
        case let message?: return .ssoFailed("Audiobookshelf refused the sign-in: \(message).")
        case nil: return .ssoFailed("Audiobookshelf didn't finish the sign-in. Try again.")
        }
    }

    private static func send(_ request: URLRequest, over transport: any HTTPTransport) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await transport.data(for: request)
        } catch let error as URLError {
            throw AudiobookshelfError.network(error.code)
        } catch {
            throw AudiobookshelfError.network(.unknown)
        }
    }

    public static func randomToken(bytes: Int = 32) -> String {
        base64URL(Data((0..<bytes).map { _ in UInt8.random(in: .min ... .max) }))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// A one-time secret (the verifier) and its fingerprint (the challenge,
    /// SHA-256) as RFC 7636 describes: the server only gets the challenge up
    /// front, and the provider checks the verifier when the code is traded.
    public struct PKCE: Sendable, Equatable {
        public let verifier: String
        public var challenge: String { AudiobookshelfSSO.base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))) }

        public init(verifier: String = AudiobookshelfSSO.randomToken()) {
            self.verifier = verifier
        }
    }
}
