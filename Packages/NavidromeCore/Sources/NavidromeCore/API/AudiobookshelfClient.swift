import Foundation
import os

/// How a client signs in to Audiobookshelf: an API key (an admin creates it;
/// it works for everything and doesn't expire unless set to), or the tokens a
/// login gave. A login's access token lasts an hour; its refresh token gets a
/// new one, and the client does that itself when a request is turned down.
public struct AudiobookshelfTokens: Sendable, Equatable, Codable {
    public var accessToken: String
    public var refreshToken: String?
    /// The server's older token, which never expires. Audio streams and
    /// downloads use it: the player fixes its request headers when an item is
    /// created, so a stream sent with the hour-long access token would stop
    /// being accepted partway through a long book (checked on ABS 2.38).
    public var streamToken: String?

    public init(accessToken: String, refreshToken: String?, streamToken: String? = nil) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.streamToken = streamToken
    }
}

public enum AudiobookshelfAuth: Sendable, Equatable {
    case apiKey(String)
    case tokens(AudiobookshelfTokens)
}

public enum AudiobookshelfError: Error, Equatable, Sendable {
    case invalidBaseURL
    case network(URLError.Code)
    /// A login the server turned down (wrong username or password).
    case badCredentials
    /// The key or token isn't accepted (and couldn't be refreshed): sign in again.
    case unauthorized
    case notFound
    case tooManyRequests
    /// The server doesn't allow Bzide's single sign-on return address.
    case ssoReturnAddressNotAllowed
    /// Single sign-on went wrong (the message says how, in words for the user).
    case ssoFailed(String)
    case httpStatus(Int)
    case decoding(String)
}

extension AudiobookshelfError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL: "That isn't a valid server address."
        case .network: "Couldn't reach the Audiobookshelf server."
        case .badCredentials: "That username or password isn't right."
        case .unauthorized: "Audiobookshelf didn't accept your login. Sign in again."
        case .notFound: "Audiobookshelf couldn't find that."
        case .tooManyRequests: "Audiobookshelf says too many tries. Wait a few minutes."
        case .ssoReturnAddressNotAllowed:
            "This server doesn't allow Bzide to sign in with SSO yet. In Audiobookshelf's settings under Authentication, add \(AudiobookshelfSSO.redirectURI) to Allowed Mobile Redirect URIs."
        case .ssoFailed(let message): message
        case .httpStatus(let code): "Audiobookshelf answered with an error (\(code))."
        case .decoding: "Audiobookshelf sent something Bzide couldn't read."
        }
    }
}

/// What a server says about itself before anyone signs in.
public struct AudiobookshelfServerInfo: Sendable, Equatable {
    public var version: String?
    public var isInitialized: Bool
    /// The ways to sign in the server offers: `local` (password) and `openid` (SSO).
    public var authMethods: [String]
    /// The text the server's admin chose for the SSO button, if any.
    public var openIDButtonText: String?

    public var offersSSO: Bool { authMethods.contains("openid") }
    /// Whether a username and password work. A server with password sign-in
    /// turned off answers a password attempt with an error, so the app only
    /// offers one when this is true. Older servers don't list methods at all,
    /// and are taken to allow passwords (see `serverInfo`).
    public var allowsPassword: Bool { authMethods.contains("local") }
}

/// The result of a password login.
public struct AudiobookshelfLogin: Sendable, Equatable {
    public var tokens: AudiobookshelfTokens
    public var userID: String
    public var username: String
    public var defaultLibraryID: String?
    public var serverVersion: String?
    public var progress: [BookProgress]
    public var bookmarks: [Bookmark]
}

/// Talks to the user's own Audiobookshelf server (a book library with a native
/// player). It's the user's server, not an outside service: it gets what the
/// user plays and where they are in each book, as the official apps send.
///
/// Credentials travel in an `Authorization: Bearer` header, never in a URL, so
/// they can't end up in logs or caches (`streamURL` and `coverURL` carry none;
/// the audio player adds `authorizationHeader` to its requests).
public actor AudiobookshelfClient {
    public let baseURL: URL
    private var auth: AudiobookshelfAuth
    private let transport: any HTTPTransport
    private let deviceID: String
    private let onTokensChanged: (@Sendable (AudiobookshelfTokens) -> Void)?
    private static let logger = Logger(subsystem: "MusicApp", category: "Audiobookshelf")

    /// - Parameters:
    ///   - deviceID: a stable id for this install, shown in the server's session list.
    ///   - onTokensChanged: called after a refresh, so the new tokens can be saved
    ///     (the refresh token changes each time).
    public init(
        baseURL: URL, auth: AudiobookshelfAuth, deviceID: String, transport: any HTTPTransport = URLSessionTransport(),
        onTokensChanged: (@Sendable (AudiobookshelfTokens) -> Void)? = nil
    ) {
        self.baseURL = baseURL
        self.auth = auth
        self.deviceID = deviceID
        self.transport = transport
        self.onTokensChanged = onTokensChanged
    }

    // MARK: - Before signing in

    /// `GET /status`: version and the ways to sign in. No credentials needed.
    public static func serverInfo(at baseURL: URL, transport: any HTTPTransport = URLSessionTransport()) async throws -> AudiobookshelfServerInfo {
        let request = try makeRequest(baseURL: baseURL, method: "GET", path: "/status")
        let data = try await perform(request, using: transport, isLogin: false)
        struct Status: Decodable {
            struct Form: Decodable { let authOpenIDButtonText: String? }
            let serverVersion: String?
            let isInit: Bool?
            let authMethods: [String]?
            let authFormData: Form?
        }
        let status = try decode(Status.self, from: data)
        return AudiobookshelfServerInfo(
            version: status.serverVersion,
            isInitialized: status.isInit ?? true,
            authMethods: status.authMethods ?? ["local"],
            openIDButtonText: status.authFormData?.authOpenIDButtonText.flatMap { $0.isEmpty ? nil : $0 }
        )
    }

    /// `POST /login`. Asks for the access and refresh tokens (`x-return-tokens`).
    public static func login(
        baseURL: URL, username: String, password: String, transport: any HTTPTransport = URLSessionTransport()
    ) async throws -> AudiobookshelfLogin {
        var request = try makeRequest(baseURL: baseURL, method: "POST", path: "/login")
        request.setValue("true", forHTTPHeaderField: "x-return-tokens")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["username": username, "password": password])
        return try loginResult(from: try await perform(request, using: transport, isLogin: true))
    }

    /// Reads the answer to a login or a token refresh.
    static func loginResult(from data: Data) throws -> AudiobookshelfLogin {
        struct Answer: Decodable {
            struct User: Decodable {
                let id: String
                let username: String?
                let token: String?
                let accessToken: String?
                let refreshToken: String?
                let mediaProgress: [BookProgress]
                let bookmarks: [Bookmark]

                private enum Keys: String, CodingKey { case id, username, token, accessToken, refreshToken, mediaProgress, bookmarks }
                init(from decoder: any Decoder) throws {
                    let c = try decoder.container(keyedBy: Keys.self)
                    id = try c.decode(String.self, forKey: .id)
                    username = try? c.decodeIfPresent(String.self, forKey: .username)
                    token = try? c.decodeIfPresent(String.self, forKey: .token)
                    accessToken = try? c.decodeIfPresent(String.self, forKey: .accessToken)
                    refreshToken = try? c.decodeIfPresent(String.self, forKey: .refreshToken)
                    mediaProgress = c.lossyArray(BookProgress.self, forKey: .mediaProgress)
                    bookmarks = c.lossyArray(Bookmark.self, forKey: .bookmarks)
                }
            }
            struct Settings: Decodable { let version: String? }
            let user: User
            let userDefaultLibraryId: String?
            let serverSettings: Settings?
        }
        let answer = try decode(Answer.self, from: data)
        // The access token is the one that's refreshed; the legacy token
        // (which never expires) is only the fallback for servers that predate it.
        guard let access = answer.user.accessToken ?? answer.user.token else {
            throw AudiobookshelfError.decoding("No token in the login answer")
        }
        return AudiobookshelfLogin(
            tokens: AudiobookshelfTokens(accessToken: access, refreshToken: answer.user.refreshToken, streamToken: answer.user.token),
            userID: answer.user.id,
            username: answer.user.username ?? "",
            defaultLibraryID: answer.userDefaultLibraryId,
            serverVersion: answer.serverSettings?.version,
            progress: answer.user.mediaProgress,
            bookmarks: answer.user.bookmarks
        )
    }

    // MARK: - Browsing

    /// The server's book libraries (podcast libraries are left out).
    public func libraries() async throws -> [AudiobookLibrary] {
        struct Entry: Decodable { let id: String; let name: String?; let mediaType: String? }
        struct Answer: Decodable { let libraries: [Entry] }
        let answer = try Self.decode(Answer.self, from: try await send("GET", "/api/libraries"))
        return answer.libraries
            .filter { $0.mediaType == "book" }
            .map { AudiobookLibrary(id: $0.id, name: $0.name ?? "Books") }
    }

    public enum Sort: String, Sendable {
        case title = "media.metadata.title"
        case author = "media.metadata.authorName"
        case added = "addedAt"
        case duration = "media.duration"
        /// A series' own order (the number each book has in it); only meaningful with a series filter.
        case sequence = "sequence"
    }

    /// Limits a book list to one author's or one series' books.
    public enum BookFilter: Sendable, Equatable {
        case author(String)
        case series(String)

        /// What the server wants: the kind, a dot, and the id in base64.
        var queryValue: String {
            switch self {
            case .author(let id): "authors.\(Data(id.utf8).base64EncodedString())"
            case .series(let id): "series.\(Data(id.utf8).base64EncodedString())"
            }
        }
    }

    /// One page of a library's books. `page` counts from 0.
    public func books(
        in libraryID: String, page: Int = 0, limit: Int = 50, sort: Sort = .title, descending: Bool = false,
        filter: BookFilter? = nil
    ) async throws -> BookPage {
        struct Answer: Decodable {
            let results: [BookSummary]
            let total: Int?
            let page: Int?

            private enum Keys: String, CodingKey { case results, total, page }
            init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: Keys.self)
                results = c.lossyArray(BookSummary.self, forKey: .results)
                total = c.lenientInt(.total)
                self.page = c.lenientInt(.page)
            }
        }
        var query = ["limit": "\(limit)", "page": "\(page)", "sort": sort.rawValue, "desc": descending ? "1" : "0", "minified": "1"]
        if let filter { query["filter"] = filter.queryValue }
        let data = try await send("GET", "/api/libraries/\(libraryID)/items", query: query)
        let answer = try Self.decode(Answer.self, from: data)
        return BookPage(books: answer.results, total: answer.total ?? answer.results.count, page: answer.page ?? page)
    }

    /// Continue Listening, Recently Added and the like, for the library's home screen.
    /// Shelves of authors, series and the like are left out.
    public func shelves(in libraryID: String, limit: Int = 10) async throws -> [BookShelf] {
        struct Shelf: Decodable {
            let id: String?
            let label: String?
            let type: String?
            let entities: [BookSummary]

            private enum Keys: String, CodingKey { case id, label, type, entities }
            init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: Keys.self)
                id = try? c.decodeIfPresent(String.self, forKey: .id)
                label = try? c.decodeIfPresent(String.self, forKey: .label)
                type = try? c.decodeIfPresent(String.self, forKey: .type)
                entities = c.lossyArray(BookSummary.self, forKey: .entities)
            }
        }
        let data = try await send("GET", "/api/libraries/\(libraryID)/personalized", query: ["limit": "\(limit)"])
        return try Self.decode([Lossy<Shelf>].self, from: data).compactMap(\.value).compactMap { shelf in
            guard shelf.type == "book", let id = shelf.id, !shelf.entities.isEmpty else { return nil }
            return BookShelf(id: id, label: shelf.label ?? id, books: shelf.entities)
        }
    }

    /// The library's series, a page at a time, by name. `page` counts from 0.
    public func series(in libraryID: String, page: Int = 0, limit: Int = 50) async throws -> BookSeriesPage {
        struct Answer: Decodable {
            let results: [BookSeries]
            let total: Int?

            private enum Keys: String, CodingKey { case results, total }
            init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: Keys.self)
                results = c.lossyArray(BookSeries.self, forKey: .results)
                total = c.lenientInt(.total)
            }
        }
        let data = try await send("GET", "/api/libraries/\(libraryID)/series", query: [
            "limit": "\(limit)", "page": "\(page)", "sort": "name", "desc": "0",
        ])
        let answer = try Self.decode(Answer.self, from: data)
        return BookSeriesPage(series: answer.results, total: answer.total ?? answer.results.count)
    }

    public func authors(in libraryID: String) async throws -> [AudiobookAuthor] {
        struct Answer: Decodable {
            let authors: [AudiobookAuthor]
            private enum Keys: String, CodingKey { case authors }
            init(from decoder: any Decoder) throws {
                authors = try decoder.container(keyedBy: Keys.self).lossyArray(AudiobookAuthor.self, forKey: .authors)
            }
        }
        return try Self.decode(Answer.self, from: try await send("GET", "/api/libraries/\(libraryID)/authors")).authors
    }

    public func search(_ text: String, in libraryID: String, limit: Int = 12) async throws -> BookSearchResults {
        struct Hit: Decodable { let libraryItem: BookSummary }
        struct Answer: Decodable {
            let book: [BookSummary]
            let authors: [AudiobookAuthor]
            private enum Keys: String, CodingKey { case book, authors }
            init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: Keys.self)
                book = c.lossyArray(Hit.self, forKey: .book).map(\.libraryItem)
                authors = c.lossyArray(AudiobookAuthor.self, forKey: .authors)
            }
        }
        let data = try await send("GET", "/api/libraries/\(libraryID)/search", query: ["q": text, "limit": "\(limit)"])
        let answer = try Self.decode(Answer.self, from: data)
        return BookSearchResults(books: answer.book, authors: answer.authors)
    }

    /// A book with its chapters and files, and where the user is in it.
    public func book(_ id: String) async throws -> Book {
        let data = try await send("GET", "/api/items/\(id)", query: ["expanded": "1", "include": "progress"])
        return try Self.decode(Book.self, from: data)
    }

    // MARK: - Listening

    /// Starts listening to a book: the server opens a session (progress syncs
    /// against it) and says which files to play and where to start. Asks for
    /// the original files (direct play), in the formats iOS plays.
    public func startPlaying(_ itemID: String, clientVersion: String) async throws -> PlaySession {
        let body: [String: Any] = [
            "deviceInfo": ["deviceId": deviceID, "clientName": "Bzide", "clientVersion": clientVersion],
            "forceDirectPlay": true,
            "forceTranscode": false,
            "supportedMimeTypes": ["audio/mpeg", "audio/mp4", "audio/x-m4a", "audio/aac", "audio/flac", "audio/x-flac", "audio/wav", "audio/x-wav", "audio/aiff"],
            "mediaPlayer": "AVPlayer",
        ]
        return try Self.decode(PlaySession.self, from: try await send("POST", "/api/items/\(itemID)/play", body: body))
    }

    /// Reports the position (seconds from the start of the book) and the time
    /// listened since the last report. A closed session answers "not found".
    public func sync(session id: String, currentTime: TimeInterval, timeListened: TimeInterval, duration: TimeInterval) async throws {
        _ = try await send("POST", "/api/session/\(id)/sync", body: Self.syncBody(currentTime, timeListened, duration))
    }

    /// Ends the session, with a last report.
    public func close(session id: String, currentTime: TimeInterval, timeListened: TimeInterval, duration: TimeInterval) async throws {
        _ = try await send("POST", "/api/session/\(id)/close", body: Self.syncBody(currentTime, timeListened, duration))
    }

    private static func syncBody(_ currentTime: TimeInterval, _ timeListened: TimeInterval, _ duration: TimeInterval) -> [String: Any] {
        ["currentTime": currentTime, "timeListened": timeListened, "duration": duration]
    }

    /// Sends listening done without the server (offline) as a finished session.
    public func uploadOfflineSession(_ session: OfflineListeningSession, clientVersion: String) async throws {
        let body: [String: Any] = [
            "id": session.id, "libraryItemId": session.itemID, "mediaType": "book", "duration": session.duration,
            "currentTime": session.currentTime, "timeListening": session.timeListened, "startTime": session.startTime,
            "startedAt": Int(session.startedAt.timeIntervalSince1970 * 1000), "updatedAt": Int(session.endedAt.timeIntervalSince1970 * 1000),
            "displayTitle": session.title, "displayAuthor": session.author ?? "", "playMethod": 3, "mediaPlayer": "Bzide",
            "deviceInfo": ["deviceId": deviceID, "clientName": "Bzide", "clientVersion": clientVersion],
        ]
        _ = try await send("POST", "/api/session/local", body: body)
    }

    /// The user's progress in one book, or `nil` if they haven't started it.
    public func progress(of itemID: String) async throws -> BookProgress? {
        do {
            return try Self.decode(BookProgress.self, from: try await send("GET", "/api/me/progress/\(itemID)"))
        } catch AudiobookshelfError.notFound {
            return nil
        }
    }

    /// Who the credentials belong to. Used to learn the username behind an API key.
    public func currentUser() async throws -> (id: String, username: String) {
        struct Answer: Decodable { let id: String; let username: String? }
        let answer = try Self.decode(Answer.self, from: try await send("GET", "/api/me"))
        return (answer.id, answer.username ?? "")
    }

    /// The user's progress in every book, and their bookmarks.
    public func me() async throws -> (progress: [BookProgress], bookmarks: [Bookmark]) {
        // The user itself at the top level, unlike a login's answer.
        struct Answer: Decodable {
            let mediaProgress: [BookProgress]
            let bookmarks: [Bookmark]
            private enum Keys: String, CodingKey { case mediaProgress, bookmarks }
            init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: Keys.self)
                mediaProgress = c.lossyArray(BookProgress.self, forKey: .mediaProgress)
                bookmarks = c.lossyArray(Bookmark.self, forKey: .bookmarks)
            }
        }
        let answer = try Self.decode(Answer.self, from: try await send("GET", "/api/me"))
        return (answer.mediaProgress, answer.bookmarks)
    }

    // MARK: - Bookmarks

    public func addBookmark(itemID: String, time: TimeInterval, title: String) async throws {
        _ = try await send("POST", "/api/me/item/\(itemID)/bookmark", body: ["time": time, "title": title])
    }

    /// Renames the bookmark at `time` (the server keys bookmarks by time).
    public func renameBookmark(itemID: String, time: TimeInterval, title: String) async throws {
        _ = try await send("PATCH", "/api/me/item/\(itemID)/bookmark", body: ["time": time, "title": title])
    }

    public func deleteBookmark(itemID: String, time: TimeInterval) async throws {
        _ = try await send("DELETE", "/api/me/item/\(itemID)/bookmark/\(Int(time))")
    }

    // MARK: - URLs and credentials for the audio player

    /// A track's address, with no credentials in it.
    public nonisolated func streamURL(for track: AudioTrack) -> URL? {
        Self.url(baseURL, path: track.contentPath, query: [:])
    }

    /// A book's cover at about `width` points (the server resizes it).
    public nonisolated func coverURL(for itemID: String, width: Int = 400) -> URL? {
        Self.url(baseURL, path: "/api/items/\(itemID)/cover", query: ["width": "\(width)", "format": "jpeg"])
    }

    /// The raw audio file of a track, for a download.
    public nonisolated func downloadURL(itemID: String, fileID: String) -> URL? {
        Self.url(baseURL, path: "/api/items/\(itemID)/file/\(fileID)/download", query: [:])
    }

    /// The header the audio player and cover requests carry. Ask again before
    /// each use: a refresh changes it.
    public func authorizationHeader() -> String {
        "Bearer \(currentToken)"
    }

    /// The header for audio requests (streams, downloads): the token that
    /// doesn't expire, when the server gave one.
    public func streamAuthorizationHeader() -> String {
        switch auth {
        case .apiKey(let key): "Bearer \(key)"
        case .tokens(let tokens): "Bearer \(tokens.streamToken ?? tokens.accessToken)"
        }
    }

    // MARK: - Requests

    private var currentToken: String {
        switch auth {
        case .apiKey(let key): key
        case .tokens(let tokens): tokens.accessToken
        }
    }

    private func send(_ method: String, _ path: String, query: [String: String] = [:], body: [String: Any]? = nil) async throws -> Data {
        let usedToken = currentToken
        do {
            return try await sendOnce(method, path, query: query, body: body)
        } catch AudiobookshelfError.unauthorized {
            // One try at a new access token (another request may just have got one).
            guard case .tokens(let tokens) = auth, tokens.refreshToken != nil else { throw AudiobookshelfError.unauthorized }
            if currentToken == usedToken { try await refreshTokens() }
            return try await sendOnce(method, path, query: query, body: body)
        }
    }

    private func sendOnce(_ method: String, _ path: String, query: [String: String], body: [String: Any]?) async throws -> Data {
        var request = try Self.makeRequest(baseURL: baseURL, method: method, path: path, query: query)
        request.setValue("Bearer \(currentToken)", forHTTPHeaderField: "Authorization")
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        return try await Self.perform(request, using: transport, isLogin: false)
    }

    /// `POST /auth/refresh`: a new access token and a new refresh token.
    private func refreshTokens() async throws {
        guard case .tokens(let tokens) = auth, let refresh = tokens.refreshToken else { throw AudiobookshelfError.unauthorized }
        var request = try Self.makeRequest(baseURL: baseURL, method: "POST", path: "/auth/refresh")
        request.setValue(refresh, forHTTPHeaderField: "x-refresh-token")
        request.setValue("true", forHTTPHeaderField: "x-return-tokens")
        let data: Data
        do {
            data = try await Self.perform(request, using: transport, isLogin: false)
        } catch AudiobookshelfError.unauthorized {
            Self.logger.notice("The refresh token isn't accepted any more: signing in again is needed")
            throw AudiobookshelfError.unauthorized
        }
        let refreshed = try Self.loginResult(from: data).tokens
        let updated = AudiobookshelfTokens(
            accessToken: refreshed.accessToken, refreshToken: refreshed.refreshToken ?? refresh,
            streamToken: refreshed.streamToken ?? tokens.streamToken
        )
        auth = .tokens(updated)
        onTokensChanged?(updated)
    }

    private static func makeRequest(baseURL: URL, method: String, path: String, query: [String: String] = [:]) throws -> URLRequest {
        guard let url = url(baseURL, path: path, query: query) else { throw AudiobookshelfError.invalidBaseURL }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if method != "GET" { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return request
    }

    /// `path` under the server's address, which may itself have a path (a
    /// server behind a reverse proxy at `/audiobookshelf`).
    nonisolated static func url(_ baseURL: URL, path: String, query: [String: String]) -> URL? {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return nil }
        let prefix = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = prefix + path
        components.queryItems = query.isEmpty ? nil : query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // A "+" in a query is read as a space by the server; base64 filters can contain one.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    private static func perform(_ request: URLRequest, using transport: any HTTPTransport, isLogin: Bool) async throws -> Data {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.data(for: request)
        } catch let error as URLError {
            throw AudiobookshelfError.network(error.code)
        } catch {
            throw AudiobookshelfError.network(.unknown)
        }
        switch response.statusCode {
        case 200..<300: return data
        case 401: throw isLogin ? AudiobookshelfError.badCredentials : AudiobookshelfError.unauthorized
        case 404: throw AudiobookshelfError.notFound
        case 429: throw AudiobookshelfError.tooManyRequests
        default:
            // The path only: no query, and credentials aren't in URLs anyway.
            logger.error("\(request.httpMethod ?? "GET", privacy: .public) \(request.url?.path ?? "", privacy: .public) failed: HTTP \(response.statusCode, privacy: .public)")
            throw AudiobookshelfError.httpStatus(response.statusCode)
        }
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            logger.error("Couldn't read the server's answer as \(String(describing: type), privacy: .public)")
            throw AudiobookshelfError.decoding(String(describing: type))
        }
    }

    private struct Lossy<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
    }
}

/// Listening done while the server couldn't be reached, to send later.
public struct OfflineListeningSession: Sendable, Equatable, Codable {
    public var id: String
    public var itemID: String
    public var title: String
    public var author: String?
    public var duration: TimeInterval
    /// Where listening started and ended, in seconds from the start of the book.
    public var startTime: TimeInterval
    public var currentTime: TimeInterval
    public var timeListened: TimeInterval
    public var startedAt: Date
    public var endedAt: Date

    public init(
        id: String = UUID().uuidString, itemID: String, title: String, author: String?, duration: TimeInterval,
        startTime: TimeInterval, currentTime: TimeInterval, timeListened: TimeInterval, startedAt: Date, endedAt: Date
    ) {
        self.id = id
        self.itemID = itemID
        self.title = title
        self.author = author
        self.duration = duration
        self.startTime = startTime
        self.currentTime = currentTime
        self.timeListened = timeListened
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}
