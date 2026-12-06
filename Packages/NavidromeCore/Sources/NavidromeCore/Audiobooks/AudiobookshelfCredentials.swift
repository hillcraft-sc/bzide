import Foundation
import Security
import Synchronization

/// Everything needed to talk to one Audiobookshelf server: kept in the
/// Keychain, apart from the Navidrome login (a user may have either or both).
public struct AudiobookshelfCredentials: Sendable, Equatable {
    public var baseURL: URL
    public var username: String
    /// Exactly one of these is set: an API key, or the tokens a login gave.
    public var apiKey: String?
    public var tokens: AudiobookshelfTokens?
    /// The book library shown, when the server has several.
    public var libraryID: String?

    public init(baseURL: URL, username: String, apiKey: String? = nil, tokens: AudiobookshelfTokens? = nil, libraryID: String? = nil) {
        self.baseURL = baseURL
        self.username = username
        self.apiKey = apiKey.flatMap { $0.isEmpty ? nil : $0 }
        self.tokens = tokens
        self.libraryID = libraryID
    }

    public var auth: AudiobookshelfAuth? {
        if let apiKey { return .apiKey(apiKey) }
        return tokens.map { .tokens($0) }
    }

    /// Whether the login travels unencrypted (plain http to a public address).
    public var exposesLogin: Bool { ServerAddress.exposesLogin(baseURL) }
}

/// Where the Audiobookshelf login is kept. The app uses
/// `KeychainAudiobookshelfCredentialStore`; tests use the in-memory one.
public protocol AudiobookshelfCredentialStore: Sendable {
    func load() throws(CredentialStoreError) -> AudiobookshelfCredentials?
    func save(_ credentials: AudiobookshelfCredentials) throws(CredentialStoreError)
    /// Succeeds even if nothing was saved.
    func delete() throws(CredentialStoreError)
}

public final class InMemoryAudiobookshelfCredentialStore: AudiobookshelfCredentialStore {
    private let stored: Mutex<AudiobookshelfCredentials?>

    public init(_ credentials: AudiobookshelfCredentials? = nil) {
        stored = Mutex(credentials)
    }

    public func load() -> AudiobookshelfCredentials? { stored.withLock { $0 } }
    public func save(_ credentials: AudiobookshelfCredentials) { stored.withLock { $0 = credentials } }
    public func delete() { stored.withLock { $0 = nil } }
}

/// One Keychain item, as for the Navidrome login, with the same access rules:
/// readable while the phone is locked (a book keeps playing), never synced
/// or backed up.
public struct KeychainAudiobookshelfCredentialStore: AudiobookshelfCredentialStore {
    private let service: String
    private let account = "audiobookshelf"

    /// `service` only needs changing to keep tests away from the real item.
    public init(service: String = "MusicApp.audiobookshelf") {
        self.service = service
    }

    public func load() throws(CredentialStoreError) -> AudiobookshelfCredentials? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw .keychain(status) }
        guard let data = result as? Data, let stored = try? JSONDecoder().decode(Stored.self, from: data) else {
            throw .unreadableData
        }
        return stored.credentials
    }

    public func save(_ credentials: AudiobookshelfCredentials) throws(CredentialStoreError) {
        guard let data = try? JSONEncoder().encode(Stored(credentials)) else { throw .unreadableData }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else { throw .keychain(updateStatus) }
        let addStatus = SecItemAdd(baseQuery.merging(attributes) { $1 } as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw .keychain(addStatus) }
    }

    public func delete() throws(CredentialStoreError) {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .keychain(status) }
    }

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// The on-disk shape, kept apart so the credentials type itself is never
    /// `Codable` and can't be written somewhere else by accident.
    private struct Stored: Codable {
        let baseURL: URL
        let username: String
        let apiKey: String?
        let tokens: AudiobookshelfTokens?
        let libraryID: String?

        init(_ credentials: AudiobookshelfCredentials) {
            baseURL = credentials.baseURL
            username = credentials.username
            apiKey = credentials.apiKey
            tokens = credentials.tokens
            libraryID = credentials.libraryID
        }

        var credentials: AudiobookshelfCredentials {
            AudiobookshelfCredentials(baseURL: baseURL, username: username, apiKey: apiKey, tokens: tokens, libraryID: libraryID)
        }
    }
}
