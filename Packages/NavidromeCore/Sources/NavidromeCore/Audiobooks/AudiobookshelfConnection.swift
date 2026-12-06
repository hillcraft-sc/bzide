import Foundation
import Observation
import os

/// The user's Audiobookshelf account in the app: whether one is connected,
/// signing in and out, and the client for it. Tokens a refresh changes are
/// saved as they change. Nothing here is shown unless a server is connected.
@MainActor
@Observable
public final class AudiobookshelfConnection {
    public private(set) var credentials: AudiobookshelfCredentials?
    /// The client for the connected server; `nil` when not connected.
    public private(set) var client: AudiobookshelfClient?
    public private(set) var libraries: [AudiobookLibrary] = []
    /// What the audiobook engine talks to: always the current client.
    public let server = AudiobookServerProxy()

    public var isConnected: Bool { credentials != nil }

    @ObservationIgnored private let store: any AudiobookshelfCredentialStore
    @ObservationIgnored private let transport: any HTTPTransport
    /// For the one request of a single sign-on that must see a redirect.
    @ObservationIgnored private let redirectlessTransport: any HTTPTransport
    @ObservationIgnored private let defaults: UserDefaults
    private static let deviceIDKey = "audiobookshelfDeviceID"
    private static let logger = Logger(subsystem: "MusicApp", category: "AudiobookshelfConnection")

    public init(
        store: any AudiobookshelfCredentialStore = KeychainAudiobookshelfCredentialStore(),
        transport: any HTTPTransport = URLSessionTransport(),
        redirectlessTransport: any HTTPTransport = URLSessionTransport(session: URLSessionTransport.noRedirectSession),
        defaults: UserDefaults = .standard
    ) {
        self.store = store
        self.transport = transport
        self.redirectlessTransport = redirectlessTransport
        self.defaults = defaults
        do {
            if let saved = try store.load() { connect(with: saved) }
        } catch {
            Self.logger.error("Couldn't read the saved Audiobookshelf login: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Signing in

    /// Checks an address the user typed and asks the server how it signs
    /// people in. Fails for an address that isn't http or https.
    public func inspect(address: String) async throws -> (url: URL, info: AudiobookshelfServerInfo) {
        let url = try Self.parse(address)
        let info = try await AudiobookshelfClient.serverInfo(at: url, transport: transport)
        return (url, info)
    }

    /// Signs in with a username and password.
    public func signIn(address: String, username: String, password: String) async throws {
        let url = try Self.parse(address)
        let login = try await AudiobookshelfClient.login(baseURL: url, username: username, password: password, transport: transport)
        let saved = AudiobookshelfCredentials(
            baseURL: url, username: login.username.isEmpty ? username : login.username,
            tokens: login.tokens, libraryID: login.defaultLibraryID
        )
        try persist(saved)
        connect(with: saved)
    }

    /// Starts a single sign-on: the page to show the user (in the system's
    /// sign-in sheet). Then `completeSSO` with the address it returns.
    public func beginSSO(address: String) async throws -> AudiobookshelfSSOSession {
        try await AudiobookshelfSSO.begin(baseURL: try Self.parse(address), transport: redirectlessTransport)
    }

    /// Finishes a single sign-on with the address the sign-in sheet returned.
    public func completeSSO(_ session: AudiobookshelfSSOSession, callbackURL: URL) async throws {
        let login = try await AudiobookshelfSSO.finish(session, callbackURL: callbackURL, transport: redirectlessTransport)
        let saved = AudiobookshelfCredentials(
            baseURL: session.serverURL, username: login.username, tokens: login.tokens, libraryID: login.defaultLibraryID
        )
        try persist(saved)
        connect(with: saved)
    }

    /// Signs in with an API key (made by an admin in the server's settings).
    /// The key is checked, and the user it belongs to is looked up.
    public func signIn(address: String, apiKey: String) async throws {
        let url = try Self.parse(address)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let probe = AudiobookshelfClient(baseURL: url, auth: .apiKey(key), deviceID: deviceID, transport: transport)
        let user = try await probe.currentUser()
        let saved = AudiobookshelfCredentials(baseURL: url, username: user.username, apiKey: key)
        try persist(saved)
        connect(with: saved)
    }

    /// Forgets the login. (Downloaded books and saved places are the caller's to remove.)
    /// Called after disconnecting, so the app can remove what belonged to the login (downloaded books).
    @ObservationIgnored public var onDisconnect: (@MainActor () -> Void)?

    public func disconnect() {
        try? store.delete()
        onDisconnect?()
        credentials = nil
        client = nil
        server.use(nil)
        libraries = []
    }

    /// Reads the server's book libraries (at sign-in, and to pick another).
    /// Keeps the chosen one if it still exists, else the first.
    public func refreshLibraries() async throws {
        guard let client, var current = credentials else { return }
        let found = try await client.libraries()
        libraries = found
        if !found.contains(where: { $0.id == current.libraryID }) {
            current.libraryID = found.first?.id
            try persist(current)
            credentials = current
        }
    }

    public func selectLibrary(_ id: String) throws {
        guard var current = credentials, libraries.contains(where: { $0.id == id }) else { return }
        current.libraryID = id
        try persist(current)
        credentials = current
    }

    // MARK: - Helpers

    /// A stable id for this install, shown in the server's list of sessions.
    public var deviceID: String {
        if let saved = defaults.string(forKey: Self.deviceIDKey) { return saved }
        let made = UUID().uuidString
        defaults.set(made, forKey: Self.deviceIDKey)
        return made
    }

    private func connect(with saved: AudiobookshelfCredentials) {
        guard let auth = saved.auth else { return }
        credentials = saved
        // The client calls this from its own actor, whenever a refresh swaps the tokens.
        let made = AudiobookshelfClient(
            baseURL: saved.baseURL, auth: auth, deviceID: deviceID, transport: transport,
            onTokensChanged: { [weak self] tokens in
                Task { @MainActor in self?.tokensChanged(tokens) }
            }
        )
        client = made
        server.use(made)
    }

    private func tokensChanged(_ tokens: AudiobookshelfTokens) {
        guard var current = credentials, current.apiKey == nil else { return }
        current.tokens = tokens
        credentials = current
        do {
            try persist(current)
        } catch {
            Self.logger.error("Couldn't save the refreshed Audiobookshelf login: \(String(describing: error), privacy: .public)")
        }
    }

    private func persist(_ credentials: AudiobookshelfCredentials) throws {
        try store.save(credentials)
    }

    /// The address as typed: http or https, with whitespace and a trailing slash dropped.
    static func parse(_ address: String) throws -> URL {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host() != nil else {
            throw AudiobookshelfError.invalidBaseURL
        }
        return url
    }
}
