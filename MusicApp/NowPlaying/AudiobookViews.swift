import NavidromeCore
import SwiftUI

// The audiobook player: the strip above the tab bar and the full screen.
// Whether these or the music ones show follows `ActivePlayback.source`.

/// "1:02:03" for the book's own timeline.
func bookTimeText(_ seconds: TimeInterval) -> String {
    Duration.seconds(Int(max(seconds, 0))).formatted(.time(pattern: .hourMinuteSecond))
}

/// "1 hour, 2 minutes, 3 seconds", for VoiceOver.
func bookTimeSpoken(_ seconds: TimeInterval) -> String {
    Duration.seconds(Int(max(seconds, 0))).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
}

private func seconds(_ interval: TimeInterval) -> String {
    "\(Int(interval)) Seconds"
}

/// What's playing as a book summary, for its cover.
private extension AudiobookEngine {
    var coverSummary: BookSummary? {
        book.map { BookSummary(id: $0.id, title: $0.title, hasCover: $0.hasCover) }
    }
}

/// The strip above the tab bar while a book is the thing playing.
struct BookMiniPlayer: View {
    let engine: AudiobookEngine
    let client: AudiobookshelfClient?
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    if let client, let summary = engine.coverSummary {
                        BookCoverView(client: client, book: summary, side: 32)
                    }
                    Text(engine.currentChapter?.title.nonEmpty ?? engine.book?.title ?? "Not Playing")
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(engine.book == nil)

            Button(engine.isPlaying ? "Pause" : "Play", systemImage: engine.isPlaying ? "pause.fill" : "play.fill") {
                engine.togglePlayPause()
            }
            Button("Skip Forward \(seconds(engine.skipForwardInterval))", systemImage: "goforward") {
                engine.skipForward()
            }
        }
        .labelStyle(.tapTarget)
        .buttonStyle(.borderless)
        .font(.title3)
        .padding(.horizontal)
        .disabled(engine.book == nil)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// Full-screen player for a book.
struct BookNowPlayingView: View {
    let engine: AudiobookEngine
    let client: AudiobookshelfClient?
    let sleepTimer: SleepTimer
    @Environment(\.dismiss) private var dismiss
    @State private var isContentsOpen = false
    /// Made for the book playing; a different book gets its own.
    @State private var bookmarks: AudiobookBookmarksModel?
    /// While the scrubber is being dragged, where it is (the engine's position keeps moving).
    @State private var scrubbing: Double?

    private static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Button("Close", systemImage: "chevron.down") { dismiss() }
                    .labelStyle(.tapTarget)
                Spacer()
            }
            Spacer(minLength: 0)
            if let client, let summary = engine.coverSummary {
                BookCoverView(client: client, book: summary, side: 280)
            }
            titles
            scrubber
            transport
            HStack(spacing: 24) {
                speedMenu
                SleepTimerMenu(timer: sleepTimer, isLive: false, endTitle: "End of Chapter").labelStyle(.tapTarget)
                Button("Add Bookmark", systemImage: "bookmark") { addBookmark() }
                    .labelStyle(.tapTarget)
                Button("Chapters and Bookmarks", systemImage: "list.bullet") { isContentsOpen = true }
                    .labelStyle(.tapTarget)
            }
            .buttonStyle(.borderless)
            Spacer(minLength: 0)
        }
        .padding()
        .task(id: engine.book?.id) { makeBookmarks() }
        .sheet(isPresented: $isContentsOpen) {
            if let book = engine.book, let bookmarks {
                BookContentsSheet(book: book, engine: engine, model: bookmarks)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func makeBookmarks() {
        guard let client, let book = engine.book else { bookmarks = nil; return }
        bookmarks = BookmarksCache.shared.model(client: client, itemID: book.id)
    }

    /// Named for the chapter, so the list says where each one is.
    private func addBookmark() {
        guard let bookmarks else { return }
        let title = engine.currentChapter?.title.nonEmpty ?? "Bookmark"
        let time = engine.position
        Task { await bookmarks.add(at: time, title: title) }
        UIAccessibility.post(notification: .announcement, argument: "Bookmark added at \(bookTimeSpoken(time))")
    }

    private var titles: some View {
        VStack(spacing: 4) {
            Text(engine.currentChapter?.title.nonEmpty ?? engine.book?.title ?? "").font(.title3.bold())
            if engine.currentChapter?.title.nonEmpty != nil {
                Text(engine.book?.title ?? "").foregroundStyle(.secondary)
            }
            if let authors = engine.book?.authors, !authors.isEmpty {
                Text(authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
            }
            if engine.isReconnecting {
                Text("Reconnecting…").font(.footnote).foregroundStyle(.secondary)
            }
            if let failure = engine.failure {
                Text(failure).font(.footnote).foregroundStyle(.red)
            }
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    private var scrubber: some View {
        let shown = scrubbing ?? engine.position
        return VStack(spacing: 2) {
            Slider(
                value: Binding(get: { scrubbing ?? engine.position }, set: { scrubbing = $0 }),
                in: 0...max(engine.duration, 1)
            ) { isEditing in
                // The seek happens when the finger lifts, not at every move.
                if !isEditing, let target = scrubbing {
                    engine.seek(to: target)
                    scrubbing = nil
                }
            }
            .accessibilityLabel("Position in the book")
            .accessibilityValue(bookTimeSpoken(shown))
            HStack {
                Text(bookTimeText(shown))
                Spacer()
                Text("-" + bookTimeText(engine.duration - shown))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
    }

    private var transport: some View {
        HStack(spacing: 18) {
            Button("Previous Chapter", systemImage: "backward.end.fill") { engine.previousChapter() }
            Button("Skip Back \(seconds(engine.skipBackInterval))", systemImage: "gobackward") { engine.skipBack() }
            Button(engine.isPlaying ? "Pause" : "Play", systemImage: engine.isPlaying ? "pause.circle.fill" : "play.circle.fill") {
                engine.togglePlayPause()
            }
            .font(.system(size: 54))
            Button("Skip Forward \(seconds(engine.skipForwardInterval))", systemImage: "goforward") { engine.skipForward() }
            Button("Next Chapter", systemImage: "forward.end.fill") { engine.nextChapter() }
        }
        .labelStyle(.tapTarget)
        .buttonStyle(.borderless)
        .font(.title2)
        .foregroundStyle(.primary)
    }

    private var speedMenu: some View {
        Menu {
            Picker("Speed", selection: Binding(get: { engine.rate }, set: { engine.rate = $0 })) {
                ForEach(Self.speeds, id: \.self) { speed in
                    Text(Self.speedText(speed)).tag(speed)
                }
            }
        } label: {
            Text(Self.speedText(engine.rate)).font(.headline).tapTarget()
        }
        .accessibilityLabel("Playback Speed")
        .accessibilityValue(Self.speedText(engine.rate))
    }

    static func speedText(_ speed: Float) -> String {
        "\(speed.formatted(.number.precision(.fractionLength(0...2))))×"
    }
}
