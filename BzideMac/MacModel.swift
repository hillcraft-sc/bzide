import Foundation
import NavidromeCore
import Observation

/// The Mac app's state: the saved login, the client and the playback engine.
/// Everything else (queue, scrobbling, recovery) is `NavidromeCore`'s.
@MainActor @Observable
final class MacModel {
    private(set) var client: SubsonicClient?
    private(set) var engine: PlaybackEngine?
    private(set) var artwork: MacArtworkCache?
    private(set) var username = ""
    var signInError: String?
    private(set) var isSigningIn = false

    @ObservationIgnored private let credentialStore = KeychainCredentialStore()
    @ObservationIgnored private let player = AVQueueAudioPlayer()
    @ObservationIgnored private let session = SystemAudioSession()
    @ObservationIgnored private let nowPlaying = MacNowPlaying()
    @ObservationIgnored private let network = SystemNetworkMonitor()
    @ObservationIgnored private let settings = StreamingSettingsModel()

    init() {
        if let saved = try? credentialStore.load() { start(with: saved) }
    }

    func signIn(serverURL: String, username: String, password: String, apiKey: String?) async {
        signInError = nil
        guard let url = URL(string: serverURL.trimmingCharacters(in: .whitespaces)),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            signInError = "Enter the full server address, starting with http:// or https://."
            return
        }
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        var credentials = ServerCredentials(baseURL: url, username: username, password: key == nil ? password : "", apiKey: key)
        isSigningIn = true
        defer { isSigningIn = false }
        do {
            if credentials.apiKey != nil {
                credentials.username = try await SubsonicClient(credentials: credentials).apiKeyUsername()
            }
            try await SubsonicClient(credentials: credentials).ping()
            try credentialStore.save(credentials)
            start(with: credentials)
        } catch {
            signInError = error.localizedDescription
        }
    }

    func signOut() {
        engine?.pause()
        try? credentialStore.delete()
        engine = nil
        client = nil
        artwork = nil
        nowPlaying.loadArtwork = nil
        username = ""
    }

    private func start(with credentials: ServerCredentials) {
        let client = SubsonicClient(credentials: credentials)
        let scrobbler = Scrobbler(
            sender: client, store: FileScrobbleStore.applicationSupport() ?? InMemoryScrobbleStore(),
            isEnabled: { [settings] in settings.settings.sendPlaysToServer }
        )
        let queueStore: any QueueStore = (try? FileQueueStore.applicationSupport()) ?? InMemoryQueueStore()
        let resolver = TrackResolver(client: client, settings: settings, network: network, downloads: NoDownloads())
        engine = PlaybackEngine(
            player: player, session: session, nowPlaying: nowPlaying, urls: resolver, store: queueStore,
            scheduler: TaskScheduler(), network: network, scrobbler: scrobbler
        )
        let artwork = MacArtworkCache.standard(client: client)
        self.artwork = artwork
        nowPlaying.loadArtwork = { [artwork] id in await artwork.image(for: id, pixels: 600) }
        self.client = client
        username = credentials.username
        Task { await scrobbler.flush() }
    }
}

/// Downloads aren't in the Mac app yet: everything streams.
private final class NoDownloads: DownloadedTrackLookup {
    func localFile(forSongID songID: String) -> URL? { nil }
    func convertedBitRate(forSongID songID: String) -> Int? { nil }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
