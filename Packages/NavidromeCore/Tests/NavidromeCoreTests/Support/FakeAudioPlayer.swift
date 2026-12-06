import Foundation
@testable import NavidromeCore

/// Records what the engine asks for and lets tests play the player's role:
/// finishing tracks, reporting time, failing.
@MainActor
final class FakeAudioPlayer: AudioPlayer {
    var onEvent: (@MainActor (PlayerEvent) -> Void)?

    private(set) var loaded: [PlayerItem] = []
    private(set) var setItemsCalls: [(items: [PlayerItem], startPosition: TimeInterval)] = []
    private(set) var isPlaying = false
    private(set) var seeks: [TimeInterval] = []
    var volume: Float = 1
    var rate: Float = 1
    private(set) var gains: [QueueEntry.ID: Float] = [:]

    func setGain(_ gain: Float, for entryID: QueueEntry.ID) {
        gains[entryID] = gain
    }

    var loadedEntryIDs: [QueueEntry.ID] { loaded.map(\.entryID) }

    func setItems(_ items: [PlayerItem], startPosition: TimeInterval) {
        loaded = items
        setItemsCalls.append((items, startPosition))
    }

    func append(_ item: PlayerItem) {
        loaded.append(item)
    }

    private(set) var replacedUpcoming: [PlayerItem] = []

    func replaceUpcoming(with item: PlayerItem) {
        loaded = Array(loaded.prefix(1)) + [item]
        replacedUpcoming.append(item)
    }

    func removeUpcoming() {
        loaded = Array(loaded.prefix(1))
    }

    func skipToNextItem() {
        finishCurrentItem()
    }

    func play() {
        isPlaying = true
        onEvent?(.statusChanged(.playing))
    }

    func pause() {
        isPlaying = false
        onEvent?(.statusChanged(.paused))
    }

    func seek(to position: TimeInterval) {
        seeks.append(position)
    }

    private(set) var rebuildCount = 0

    func rebuild() {
        rebuildCount += 1
        loaded = []
        isPlaying = false
    }

    // MARK: - Simulating the real player

    /// What AVQueuePlayer does when a track ends or is skipped.
    func finishCurrentItem() {
        guard !loaded.isEmpty else { return }
        loaded.removeFirst()
        if let next = loaded.first {
            onEvent?(.currentItemChanged(next.entryID))
        } else {
            isPlaying = false
            onEvent?(.reachedEnd)
            onEvent?(.currentItemChanged(nil))
        }
    }

    func report(_ event: PlayerEvent) {
        onEvent?(event)
    }
}

struct FakeStreamURLs: StreamURLProviding {
    var failingSongIDs: Set<String> = []
    /// Volume normalization per song id; 1 for others.
    var gains: [String: Float] = [:]

    func gain(for song: Song) -> Float {
        gains[song.id] ?? 1
    }

    struct NoURL: Error {}

    func streamURL(for song: Song) throws -> URL {
        if failingSongIDs.contains(song.id) { throw NoURL() }
        return URL(string: "https://music.example.test/rest/stream?id=\(song.id)")!
    }
}
