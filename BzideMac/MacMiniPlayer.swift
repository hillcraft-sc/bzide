import NavidromeCore
import SwiftUI

/// A small player for the menu bar and the mini player window: what's playing
/// and the transport buttons, for music or a book, whichever is active.
struct MacMiniPlayer: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    private var isBook: Bool { model.activePlayback?.source == .book && model.books.book != nil }

    var body: some View {
        HStack(spacing: 12) {
            cover.frame(width: 64, height: 64).clipShape(.rect(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.headline).lineLimit(1)
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                controls
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(width: 320)
    }

    @ViewBuilder private var cover: some View {
        if isBook, let client = model.audiobooks.client, let book = model.books.book {
            MacBookCover(client: client, book: BookSummary(id: book.id, title: book.title, hasCover: book.hasCover))
        } else if let library = model.library {
            MacCover(library: library, coverArtID: library.engine.currentCoverArtID)
        } else {
            Rectangle().fill(.quaternary)
        }
    }

    private var title: String {
        if isBook { return model.books.currentChapter?.title ?? model.books.book?.title ?? "Not Playing" }
        return model.library?.engine.currentTitle ?? "Not Playing"
    }

    private var subtitle: String {
        if isBook { return model.books.book?.title ?? "" }
        return model.library?.engine.currentSubtitle ?? ""
    }

    @ViewBuilder private var controls: some View {
        HStack(spacing: 20) {
            if isBook {
                let engine = model.books
                Button("Skip Back", systemImage: "gobackward") { engine.skipBack() }
                Button(engine.isPlaying ? "Pause" : "Play", systemImage: engine.isPlaying ? "pause.fill" : "play.fill") { engine.togglePlayPause() }
                Button("Skip Forward", systemImage: "goforward") { engine.skipForward() }
            } else if let engine = model.library?.engine {
                Button("Previous", systemImage: "backward.fill") { engine.previous() }
                Button(engine.status == .playing ? "Pause" : "Play", systemImage: engine.status == .playing ? "pause.fill" : "play.fill") {
                    engine.togglePlayPause()
                }
                .font(.title2)
                Button("Next", systemImage: "forward.fill") { engine.next() }.disabled(!engine.canGoNext)
            }
            Spacer(minLength: 0)
            Button("Open Bzide", systemImage: "macwindow") {
                NSApp.activate()
                if NSApp.windows.allSatisfy({ !$0.isVisible || $0.title == "Mini Player" }) { openWindow(id: "main") }
            }
            .help("Open Bzide")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .font(.title3)
    }
}
