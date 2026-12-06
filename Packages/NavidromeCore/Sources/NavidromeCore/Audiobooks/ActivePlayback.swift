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

    /// Music holds everything at launch (its engine sets itself up).
    public private(set) var source: Source = .music

    @ObservationIgnored private let music: PlaybackEngine
    @ObservationIgnored private let books: AudiobookEngine

    public init(music: PlaybackEngine, books: AudiobookEngine) {
        self.music = music
        self.books = books
        music.onWillStartPlayback = { [weak self] in self?.switchTo(.music) }
        books.onWillStartPlayback = { [weak self] in self?.switchTo(.book) }
    }

    private func switchTo(_ new: Source) {
        guard new != source else { return }
        switch new {
        case .book:
            music.yieldPlayback()
            books.attach()
        case .music:
            books.yieldPlayback()
            music.attach()
        }
        source = new
    }
}
