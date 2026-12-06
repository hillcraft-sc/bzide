import NavidromeCore
import SwiftUI

/// A book: its details, a Play or Resume button, and its chapters.
struct BookDetailView: View {
    let client: AudiobookshelfClient
    let summary: BookSummary
    let engine: AudiobookEngine
    @State private var model: AudiobookDetailModel

    init(client: AudiobookshelfClient, summary: BookSummary, engine: AudiobookEngine) {
        self.client = client
        self.summary = summary
        self.engine = engine
        _model = State(initialValue: AudiobookDetailModel(client: client, itemID: summary.id))
    }

    var body: some View {
        List {
            header
            switch model.state {
            case .loading:
                Section { ProgressView().frame(maxWidth: .infinity) }
            case .failed(let message):
                Section {
                    Text(message).foregroundStyle(.secondary)
                    Button("Try Again") { Task { await model.load() } }
                }
            case .loaded(let book):
                playSection(book)
                if let description = book.description, !description.isEmpty {
                    Section("About") { Text(description) }.themedRows(grouped: true)
                }
                if !book.chapters.isEmpty { chapters(book) }
            }
        }
        .themedList(grouped: true)
        .navigationTitle(summary.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load() }
        .refreshable { await model.load() }
    }

    // MARK: - Pieces

    private var header: some View {
        let book = model.book
        return Section {
            HStack(alignment: .top, spacing: 16) {
                BookCoverView(client: client, book: summary, side: 120)
                VStack(alignment: .leading, spacing: 4) {
                    Text(book?.title ?? summary.title).font(.headline)
                    if let subtitle = book?.subtitle ?? summary.subtitle { Text(subtitle).font(.subheadline) }
                    if let authors = book?.authors.nonEmptyList ?? summary.author.map({ [$0] }) {
                        Text("By \(authors.joined(separator: ", "))").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let narrators = book?.narrators.nonEmptyList {
                        Text("Narrated by \(narrators.joined(separator: ", "))").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let series = book?.series.nonEmptyList ?? summary.series.map({ [$0] }) {
                        Text(series.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
                    }
                    let length = book?.duration ?? summary.duration
                    if length > 0 {
                        Text(Duration.seconds(length).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
        .themedRows(grouped: true)
    }

    private func isCurrent(_ book: Book) -> Bool { engine.book?.id == book.id }

    private func playSection(_ book: Book) -> some View {
        let place = isCurrent(book) ? engine.position : engine.resumePosition(of: book)
        let playing = isCurrent(book) && engine.isPlaying
        return Section {
            Button {
                if playing { engine.pause() } else if isCurrent(book) { engine.play() } else { engine.play(book) }
            } label: {
                // Built from an icon and text, as a Label drops its icon in a list row.
                HStack(spacing: 8) {
                    Image(systemName: playing ? "pause.fill" : "play.fill").accessibilityHidden(true)
                    Text(playing ? "Pause" : (place > 1 ? "Resume" : "Play"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            if place > 1, book.duration > 0 {
                ProgressView(value: min(place / book.duration, 1))
                    .accessibilityLabel("Progress")
                    .accessibilityValue("\(Int(min(place / book.duration, 1) * 100)) percent, \(bookTimeSpoken(book.duration - place)) left")
                Text("\(bookTimeText(place)) in, \(Duration.seconds(book.duration - place).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))) left")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .themedRows(grouped: true)
    }

    private func chapters(_ book: Book) -> some View {
        Section("Chapters") {
            ForEach(book.chapters) { chapter in
                Button {
                    engine.play(book, from: chapter.start)
                } label: {
                    HStack {
                        // A symbol as well as emphasis: the current chapter isn't marked by color alone.
                        if isCurrent(book), engine.currentChapter?.id == chapter.id {
                            Image(systemName: "speaker.wave.2.fill").accessibilityLabel("Playing")
                        }
                        Text(chapter.title.isEmpty ? "Chapter \(chapter.id + 1)" : chapter.title)
                        Spacer()
                        Text(bookTimeText(chapter.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Plays from \(bookTimeSpoken(chapter.start))")
            }
        }
        .themedRows(grouped: true)
    }
}

private extension Array where Element == String {
    var nonEmptyList: [String]? { isEmpty ? nil : self }
}
