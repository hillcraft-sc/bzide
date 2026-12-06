import Foundation
import Observation
import os

/// Where the user is in a book, as this device knows it.
public struct LocalBookPosition: Sendable, Equatable, Codable {
    public var itemID: String
    /// Seconds from the start of the book.
    public var position: TimeInterval
    public var duration: TimeInterval
    public var updatedAt: Date
    public var isFinished: Bool

    public init(itemID: String, position: TimeInterval, duration: TimeInterval, updatedAt: Date, isFinished: Bool = false) {
        self.itemID = itemID
        self.position = position
        self.duration = duration
        self.updatedAt = updatedAt
        self.isFinished = isFinished
    }
}

private struct StoredProgress: Sendable, Codable {
    var positions: [String: LocalBookPosition] = [:]
    /// Listening done without the server, still to send.
    var pendingSessions: [OfflineListeningSession] = []
}

/// Book positions kept on this device, so a book resumes where it was even
/// offline or if the server hasn't heard yet, plus listening that still has
/// to be sent to the server. The server's own progress is the other source;
/// the newer of the two wins (see `startPosition(for:)`).
@MainActor
@Observable
public final class BookProgressStore {
    public private(set) var positions: [String: LocalBookPosition] = [:]
    public private(set) var pendingSessions: [OfflineListeningSession] = []

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let writer: BackgroundFileWriter<StoredProgress>
    private static let logger = Logger(subsystem: "MusicApp", category: "BookProgressStore")

    public init(fileURL: URL) {
        self.fileURL = fileURL
        writer = BackgroundFileWriter(fileURL: fileURL)
        if let data = try? Data(contentsOf: fileURL) {
            do {
                let stored = try JSONDecoder().decode(StoredProgress.self, from: data)
                positions = stored.positions
                pendingSessions = stored.pendingSessions
            } catch {
                Self.logger.error("Book progress unreadable, starting empty: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// `Application Support/BookProgress.json`.
    public static func applicationSupportFile() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "BookProgress.json")
    }

    public func position(for itemID: String) -> LocalBookPosition? {
        positions[itemID]
    }

    public func save(_ position: LocalBookPosition) {
        positions[position.itemID] = position
        persist()
    }

    public func forget(_ itemID: String) {
        positions[itemID] = nil
        persist()
    }

    public func addPending(_ session: OfflineListeningSession) {
        pendingSessions.append(session)
        persist()
    }

    public func removePending(id: String) {
        pendingSessions.removeAll { $0.id == id }
        persist()
    }

    /// Where to start a book: the newer of this device's position and the
    /// server's. A finished book starts over. 0 when neither knows it.
    public func startPosition(for itemID: String, server: BookProgress?) -> TimeInterval {
        let local = positions[itemID]
        let serverDate = server?.lastUpdate ?? .distantPast
        let localDate = local?.updatedAt ?? .distantPast
        if let local, localDate >= serverDate {
            return local.isFinished ? 0 : local.position
        }
        if let server {
            return server.isFinished ? 0 : server.currentTime
        }
        return 0
    }

    private func persist() {
        writer.save(StoredProgress(positions: positions, pendingSessions: pendingSessions))
    }
}
