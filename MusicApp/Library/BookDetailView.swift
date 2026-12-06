import NavidromeCore
import SwiftUI

/// A book: its details, a Play or Resume button, and its chapters.
struct BookDetailView: View {
    let client: AudiobookshelfClient
    let summary: BookSummary
    let engine: AudiobookEngine
    let downloads: BookDownloadManager
    @State private var model: AudiobookDetailModel
    @State private var bookmarks: AudiobookBookmarksModel

    init(client: AudiobookshelfClient, summary: BookSummary, engine: AudiobookEngine, downloads: BookDownloadManager) {
        self.client = client
        self.summary = summary
        self.engine = engine
        self.downloads = downloads
        _model = State(initialValue: AudiobookDetailModel(
            client: client, itemID: summary.id, offlineCopy: { [downloads] in downloads.downloadedBook(summary.id) }
        ))
        _bookmarks = State(initialValue: BookmarksCache.shared.model(client: client, itemID: summary.id))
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
                if model.isOffline {
                    Section { Text("Can't reach the server. Showing the copy saved on this iPhone.").font(.footnote).foregroundStyle(.secondary) }
                }
                playSection(book)
                downloadSection(book)
                if let description = book.description, !description.isEmpty {
                    Section("About") { Text(description) }.themedRows(grouped: true)
                }
                BookBookmarksSection(book: book, engine: engine, model: bookmarks)
                if !book.chapters.isEmpty { BookChaptersSection(book: book, engine: engine) }
            }
        }
        .themedList(grouped: true)
        .navigationTitle(summary.title)
        .navigationBarTitleDisplayMode(.inline)
        // So "play this" on the page means this book.
        .siriEntity(bookID: summary.id)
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

    private func downloadSection(_ book: Book) -> some View {
        Section {
            switch downloads.state(ofBook: book.id) {
            case .notDownloaded:
                Button("Download", systemImage: "arrow.down.circle") { downloads.download(book) }
            case .waiting:
                Label("Waiting to download", systemImage: "clock")
                Button("Cancel Download", role: .destructive) { downloads.remove(book.id) }
            case .downloading(let progress):
                ProgressView(value: progress) { Text("Downloading") }
                    .accessibilityValue("\(Int(progress * 100)) percent")
                Button("Cancel Download", role: .destructive) { downloads.remove(book.id) }
            case .done:
                Label("Downloaded", systemImage: "checkmark.circle.fill")
                Button("Remove Download", role: .destructive) { downloads.remove(book.id) }
            case .failed(let message):
                Text("Download stopped: \(message)").font(.footnote).foregroundStyle(.secondary)
                Button("Try Again", systemImage: "arrow.clockwise") { downloads.retryFailed(book.id) }
                Button("Remove Download", role: .destructive) { downloads.remove(book.id) }
            }
        } footer: {
            if case .notDownloaded = downloads.state(ofBook: book.id) {
                Text("Saves the book on this iPhone so it plays without a connection.")
            }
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
}

private extension Array where Element == String {
    var nonEmptyList: [String]? { isEmpty ? nil : self }
}
