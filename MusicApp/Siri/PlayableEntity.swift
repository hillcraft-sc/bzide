import AppIntents
import Foundation
import MediaIntents
import NavidromeCore
import os

/// Anything Siri can play or add to a playlist.
@UnionValue
enum PlayableEntity {
    case song(SongEntity)
    case album(AlbumEntity)
    case artist(ArtistEntity)
    case playlist(PlaylistEntity)
    case audiobook(AudiobookEntity)

    nonisolated var title: String {
        switch self {
        case .song(let song): song.title
        case .album(let album): album.title
        case .artist(let artist): artist.name
        case .playlist(let playlist): playlist.title
        case .audiobook(let book): book.title ?? ""
        }
    }

    /// Where the songs come from; `nil` for an audiobook, which isn't songs.
    nonisolated var source: SongSource? {
        switch self {
        case .song(let song): .songs([Song(id: song.id, title: song.title, artist: song.artistName, duration: Int(song.duration))])
        case .album(let album): .album(id: album.id)
        case .artist(let artist): .artist(id: artist.id)
        case .playlist(let playlist): .playlist(id: playlist.id)
        case .audiobook: nil
        }
    }
}

extension PlayableEntity {
    /// Siri's audio search: "play Kind of Blue in Bzide", or just "play music
    /// in Bzide". On iOS 27, Siri sends these here and falls back to Apple
    /// Music if the answer is empty or slow (Gitea #34), so the work is done by
    /// `AudioRequestFinder`, which answers within a few seconds.
    struct AudioSearchQuery: IntentValueQuery {
        private static let logger = Logger(subsystem: "MusicApp", category: "Siri")

        func values(for input: AudioSearch) async throws -> [PlayableEntity] {
            let started = ContinuousClock.now
            // Either server alone is enough: music, audiobooks, or both.
            let (finder, bookFinder) = await MainActor.run { (try? SiriAccess.library().audioFinder, SiriBooks.finder()) }
            guard finder != nil || bookFinder != nil else { throw SiriError.signedOut }
            let matches: [AudioMatch]
            var books: [BookSummary] = []
            var booksFirst = false
            let kind: String
            switch input.criteria {
            case .searchQuery(let query):
                kind = "search"
                // The words Siri sent, readable in debug builds (installed
                // from Xcode) to see what Siri heard; private otherwise.
                #if DEBUG
                Self.logger.notice("Audio search for \(query, privacy: .public)")
                #else
                Self.logger.notice("Audio search for \(query, privacy: .private)")
                #endif
                async let music = finder?.find(query) ?? []
                async let found = bookFinder?.find(query) ?? []
                matches = await music
                books = await found
                // "The audiobook Dune", or a book of exactly that name, beats music.
                booksFirst = BookRequestFinder.parse(query).namesBooks || books.first.map { BookRequestFinder.isExactMatch($0, for: query) } == true
            case .unspecified:
                kind = "unspecified"
                if let finder {
                    matches = await finder.unspecified()
                } else {
                    // Only audiobooks connected: "play" means the book.
                    matches = []
                    if let book = await bookFinder?.resume() { books = [book] }
                }
            default:
                // A web address: nothing in a Navidrome library has one.
                kind = "other"
                matches = []
            }
            let elapsed = ContinuousClock.now - started
            Self.logger.notice("Audio search (\(kind, privacy: .public)): \(matches.count) songs and \(books.count) books in \(elapsed, privacy: .public)")
            return await MainActor.run {
                let music = matches.map(PlayableEntity.init)
                let audiobooks = books.map { PlayableEntity.audiobook(AudiobookEntity($0)) }
                return booksFirst ? audiobooks + music : music + audiobooks
            }
        }
    }

    init(_ match: AudioMatch) {
        switch match {
        case .song(let song), .resume(let song): self = .song(SongEntity(song))
        case .album(let album): self = .album(AlbumEntity(album))
        case .artist(let artist): self = .artist(ArtistEntity(artist))
        case .playlist(let playlist): self = .playlist(PlaylistEntity(playlist))
        case .randomMix: self = .playlist(.randomMix)
        }
    }
}
