import NavidromeCore
import SwiftUI

/// What the audiobook player screen's right side shows.
enum BookTab { case chapters, bookmarks }

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

private extension AudiobookEngine {
    var coverSummary: BookSummary? { book.map { BookSummary(id: $0.id, title: $0.title, hasCover: $0.hasCover) } }
}

/// The bottom bar while a book is what's playing: the book's own controls
/// (skip back and forward, chapters), what's playing, and speed.
struct MacBookBar: View {
    let model: AppModel
    @Binding var isPlayerOpen: Bool

    private var engine: AudiobookEngine { model.books }

    var body: some View {
        HStack(spacing: 16) {
            HStack(spacing: 18) {
                Button("Previous Chapter", systemImage: "backward.end.fill") { engine.previousChapter() }
                Button("Skip Back", systemImage: "gobackward") { engine.skipBack() }
                Button(engine.isPlaying ? "Pause" : "Play", systemImage: engine.isPlaying ? "pause.fill" : "play.fill") {
                    engine.togglePlayPause()
                }
                .font(.title)
                Button("Skip Forward", systemImage: "goforward") { engine.skipForward() }
                Button("Next Chapter", systemImage: "forward.end.fill") { engine.nextChapter() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .font(.title3)
            .frame(width: 340, alignment: .leading)

            HStack(spacing: 10) {
                Button { isPlayerOpen = true } label: {
                    if let client = model.audiobooks.client, let summary = engine.coverSummary {
                        MacBookCover(client: client, book: summary, corner: 4).frame(width: 44, height: 44)
                    }
                }
                .buttonStyle(.plain)
                VStack(spacing: 2) {
                    Text(engine.currentChapter?.title.nonEmpty ?? engine.book?.title ?? "Not Playing")
                        .font(.callout.weight(.medium)).lineLimit(1)
                    Text(engine.book?.title ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    MacBookScrubber(engine: engine, ink: nil)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .frame(maxWidth: 620)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
            .frame(maxWidth: .infinity)

            HStack(spacing: 16) {
                MacVolumeSlider(model: model)
                MacSpeedMenu(engine: engine)
                Button("Player", systemImage: "list.bullet") { isPlayerOpen = true }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.title3).help("Chapters and Bookmarks")
                MacAirPlayPicker().frame(width: 24, height: 24).help("AirPlay")
            }
            .frame(width: 340, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

/// Elapsed and remaining time over a slider, for the whole book.
struct MacBookScrubber: View {
    let engine: AudiobookEngine
    /// `nil` for the system colors (the bar); a color for the dark player screen.
    let ink: Color?
    @State private var scrubPosition: Double?

    var body: some View {
        let duration = engine.duration
        if duration > 0 {
            HStack(spacing: 6) {
                Text(bookTimeText(scrubPosition ?? engine.position))
                Slider(value: Binding(get: { scrubPosition ?? min(engine.position, duration) }, set: { scrubPosition = $0 }), in: 0...duration) { editing in
                    if !editing, let target = scrubPosition {
                        engine.seek(to: target)
                        scrubPosition = nil
                    }
                }
                .controlSize(.mini)
                .accessibilityLabel("Position")
                Text("-" + bookTimeText(max(duration - (scrubPosition ?? engine.position), 0)))
            }
            .font(.caption2).monospacedDigit()
            .foregroundStyle(ink ?? .secondary)
        } else {
            Color.clear.frame(height: 10)
        }
    }
}

/// Playback speed, 0.5× to 3×.
struct MacSpeedMenu: View {
    let engine: AudiobookEngine

    var body: some View {
        Menu {
            Picker("Speed", selection: Binding(get: { engine.rate }, set: { engine.rate = $0 })) {
                ForEach(AudiobookEngine.speedChoices, id: \.self) { Text(Self.text($0)).tag($0) }
            }
        } label: {
            Text(Self.text(engine.rate)).font(.headline.monospacedDigit())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Playback Speed")
    }

    static func text(_ speed: Float) -> String {
        "\(speed.formatted(.number.precision(.fractionLength(0...2))))×"
    }
}

/// The audiobook player screen, over the whole window like the music one:
/// cover and controls on the left, chapters or bookmarks on the right.
struct MacBookPlayerScreen: View {
    let model: AppModel
    @Binding var isOpen: Bool
    @State private var tab: BookTab = .chapters
    @State private var renaming: Bookmark?
    @State private var newTitle = ""

    private var engine: AudiobookEngine { model.books }

    var body: some View {
        ZStack {
            background
            if let book = engine.book {
                HStack(spacing: 40) {
                    controls(book).frame(maxWidth: 440).frame(maxWidth: .infinity)
                    Group {
                        switch tab {
                        case .chapters: chapters(book)
                        case .bookmarks: bookmarks(book)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 48).padding(.top, 70).padding(.bottom, 56)
            } else {
                ContentUnavailableView("Nothing Playing", systemImage: "book")
            }
            chrome
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onExitCommand { isOpen = false }
        .alert("Rename Bookmark", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newTitle)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                if let renaming, let book = engine.book, let client = model.audiobooks.client {
                    let list = BookmarksCache.shared.model(client: client, itemID: book.id)
                    Task { await list.rename(renaming, to: newTitle) }
                }
            }
        }
    }

    private var background: some View {
        Color.black.overlay {
            ZStack {
                if let client = model.audiobooks.client, let summary = engine.coverSummary {
                    MacBookCover(client: client, book: summary, corner: 0)
                        .frame(width: 900, height: 900).blur(radius: 120).saturation(1.3).opacity(0.8)
                }
                Color.black.opacity(0.35)
            }
        }
        .clipped()
        .ignoresSafeArea()
    }

    private var chrome: some View {
        VStack {
            HStack {
                Button("Close", systemImage: "xmark") { isOpen = false }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.body.weight(.semibold))
                    .frame(width: 40, height: 40).background(.white.opacity(0.15), in: .circle)
                    .contentShape(.circle)
                    .padding(.leading, 84).help("Close")
                Spacer()
                MacAirPlayPicker().frame(width: 28, height: 28)
            }
            .padding(.top, 8).padding(.trailing, 16)
            Spacer()
            HStack {
                Spacer()
                HStack(spacing: 4) {
                    tabButton("Chapters", "list.bullet", .chapters)
                    tabButton("Bookmarks", "bookmark", .bookmarks)
                }
                .padding(4).background(.white.opacity(0.12), in: .capsule)
            }
            .padding([.bottom, .trailing], 16)
        }
    }

    private func tabButton(_ title: String, _ symbol: String, _ value: BookTab) -> some View {
        Button(title, systemImage: symbol) { tab = value }
            .labelStyle(.iconOnly).buttonStyle(.plain).frame(width: 34, height: 26)
            .background(tab == value ? AnyShapeStyle(.white.opacity(0.28)) : AnyShapeStyle(.clear), in: .capsule)
            .help(title)
    }

    // MARK: Left

    private func controls(_ book: Book) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 0)
            if let client = model.audiobooks.client, let summary = engine.coverSummary {
                MacBookCover(client: client, book: summary, corner: 10)
                    .shadow(color: .black.opacity(0.5), radius: 24, y: 10)
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(engine.currentChapter?.title.nonEmpty ?? book.title).font(.title3.weight(.semibold)).lineLimit(2)
                    Text([book.title, book.authors.first].compactMap { $0 }.joined(separator: " — "))
                        .foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                Spacer()
                Button("Add Bookmark", systemImage: "bookmark") { addBookmark(book) }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .frame(width: 30, height: 30).background(.white.opacity(0.15), in: .circle)
                    .help("Add Bookmark")
                MacSleepTimerMenu(timer: model.bookSleepTimer, isLive: false)
            }
            MacBookScrubber(engine: engine, ink: .white.opacity(0.6))
            HStack {
                MacSpeedMenu(engine: engine)
                Spacer()
                Button("Previous Chapter", systemImage: "backward.end.fill") { engine.previousChapter() }
                Spacer()
                Button("Skip Back", systemImage: "gobackward") { engine.skipBack() }.font(.title)
                Spacer()
                Button(engine.isPlaying ? "Pause" : "Play", systemImage: engine.isPlaying ? "pause.fill" : "play.fill") {
                    engine.togglePlayPause()
                }
                .font(.system(size: 40))
                Spacer()
                Button("Skip Forward", systemImage: "goforward") { engine.skipForward() }.font(.title)
                Spacer()
                Button("Next Chapter", systemImage: "forward.end.fill") { engine.nextChapter() }
            }
            .labelStyle(.iconOnly).buttonStyle(.plain).font(.title3)
            MacVolumeSlider(model: model, ink: .white.opacity(0.7)).frame(maxWidth: .infinity)
            Spacer(minLength: 0)
        }
    }

    private func addBookmark(_ book: Book) {
        guard let client = model.audiobooks.client else { return }
        let list = BookmarksCache.shared.model(client: client, itemID: book.id)
        let title = engine.currentChapter?.title.nonEmpty ?? "Bookmark"
        let time = engine.position
        Task { await list.add(at: time, title: title) }
    }

    // MARK: Right

    private func chapters(_ book: Book) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Chapters").font(.title3.bold())
            Divider().overlay(.white.opacity(0.2))
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(book.chapters) { chapter in
                            let isCurrent = engine.currentChapter?.id == chapter.id
                            HStack {
                                if isCurrent { Image(systemName: "speaker.wave.2.fill") }
                                Text(chapter.title.isEmpty ? "Chapter \(chapter.id + 1)" : chapter.title)
                                    .fontWeight(isCurrent ? .semibold : .regular)
                                Spacer()
                                Text(bookTimeText(chapter.start)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
                            }
                            .padding(.vertical, 8)
                            .foregroundStyle(isCurrent ? .white : .white.opacity(0.75))
                            .contentShape(.rect)
                            .onTapGesture(count: 2) { engine.play(book, from: chapter.start) }
                            .id(chapter.id)
                        }
                    }
                }
                .onAppear { if let id = engine.currentChapter?.id { proxy.scrollTo(id, anchor: .center) } }
            }
        }
    }

    private func bookmarks(_ book: Book) -> some View {
        let list = model.audiobooks.client.map { BookmarksCache.shared.model(client: $0, itemID: book.id) }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Bookmarks").font(.title3.bold())
            Divider().overlay(.white.opacity(0.2))
            if let list {
                if list.bookmarks.isEmpty {
                    ContentUnavailableView("No Bookmarks", systemImage: "bookmark", description: Text("Add one with the bookmark button."))
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(list.bookmarks) { bookmark in
                                HStack {
                                    Text(bookmark.title.isEmpty ? "Bookmark" : bookmark.title)
                                    Spacer()
                                    Text(bookTimeText(bookmark.time)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
                                }
                                .padding(.vertical, 8)
                                .contentShape(.rect)
                                .onTapGesture(count: 2) { engine.play(book, from: bookmark.time) }
                                .contextMenu {
                                    Button("Play from Here", systemImage: "play.fill") { engine.play(book, from: bookmark.time) }
                                    Button("Rename…", systemImage: "pencil") { newTitle = bookmark.title; renaming = bookmark }
                                    Button("Delete", systemImage: "trash", role: .destructive) { Task { await list.delete(bookmark) } }
                                }
                            }
                        }
                    }
                }
            }
        }
        .task { await list?.load() }
    }
}
