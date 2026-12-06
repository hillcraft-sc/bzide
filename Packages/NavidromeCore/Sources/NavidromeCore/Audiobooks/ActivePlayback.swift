import Foundation
import Observation

/// Which of the two engines, music or an audiobook, holds the player, the
/// audio session and the lock screen. Only one does at a time: starting one
/// makes the other pause and let go, and the commands from the lock screen,
/// headphones and CarPlay go to whichever is active.
@MainActor
@Observable
public final class ActivePlayback {
    public enum Source: Sendable, Equatable {
        case music
        case book
    }

    /// Music holds everything at launch (its engine sets itself up), unless
    /// there is no music server: then the books do.
    public private(set) var source: Source = .music

    @ObservationIgnored private var music: PlaybackEngine?
    @ObservationIgnored private let books: AudiobookEngine

    /// `music` is `nil` when only an audiobook server is connected.
    public init(music: PlaybackEngine?, books: AudiobookEngine) {
        self.books = books
        books.onWillStartPlayback = { [weak self] in self?.switchTo(.book) }
        setMusic(music)
    }

    /// A music server was connected (or signed out of) while the app runs.
    /// A book that is playing keeps the player: a new music engine sets itself
    /// up as the holder, so it is made to let go again.
    public func setMusic(_ engine: PlaybackEngine?) {
        music?.onWillStartPlayback = nil
        music = engine
        engine?.onWillStartPlayback = { [weak self] in self?.switchTo(.music) }
        if let engine {
            if source == .book, books.book != nil {
                engine.yieldPlayback()
                books.attach()
            } else {
                // Nothing is playing from a book: music, set up now, holds everything.
                if source == .book { books.yieldPlayback() }
                engine.attach()
                source = .music
            }
        } else {
            books.attach()
            source = .book
        }
    }

    private func switchTo(_ new: Source) {
        guard new != source else { return }
        switch new {
        case .book:
            music?.yieldPlayback()
            books.attach()
        case .music:
            books.yieldPlayback()
            music?.attach()
        }
        source = new
    }
}
