import CarPlay
import NavidromeCore
import UIKit

/// CarPlay's Audiobooks tab (Gitea #68), filled from the same models as the
/// phone's audiobook Library: Continue Listening and the other shelves, then
/// All Books, Authors, Series and Downloaded. Choosing a book plays it from
/// where it was and shows CarPlay's Now Playing, which runs off the same Now
/// Playing info as the lock screen (see `CarPlayNowPlaying` for the chapters
/// and speed buttons).
extension CarPlayController {
    func audiobooksTab() -> CPListTemplate {
        let template = loadingTemplate(title: "Audiobooks", systemImage: "books.vertical")
        audiobooksList = template
        Task { await fillAudiobooks() }
        return template
    }

    /// The connected server's client and library, asking it for its libraries first if none is chosen yet.
    private func bookLibrary() async -> (client: AudiobookshelfClient, id: String)? {
        let connection = model.audiobooks
        if connection.credentials?.libraryID == nil { try? await connection.refreshLibraries() }
        guard let client = connection.client, let id = connection.credentials?.libraryID else { return nil }
        return (client, id)
    }

    func fillAudiobooks() async {
        guard let template = audiobooksList else { return }
        guard let library = await bookLibrary() else {
            template.emptyViewTitleVariants = ["Choose an audiobook library on your iPhone"]
            return
        }
        let home = AudiobookHomeModel(client: library.client, libraryID: library.id)
        await home.load()
        switch home.state {
        case .loaded(let shelves):
            var sections = shelves.prefix(max(Self.maxSections - 1, 1)).map { shelf in
                CPListSection(
                    items: shelf.books.prefix(Self.maxItems).map { bookItem($0, client: library.client) },
                    header: shelf.label, sectionIndexTitle: nil
                )
            }
            sections.append(CPListSection(items: browseItems(library, includesServerLists: true)))
            template.updateSections(sections)
            template.emptyViewTitleVariants = ["No Books"]
        case .failed(let message):
            // Books on the iPhone can still be played without the server.
            let retry = CPListItem(text: "Try Again", detailText: message, image: UIImage(systemName: "arrow.clockwise"))
            retry.handler = { [weak self] _, completion in
                Task { await self?.fillAudiobooks() }
                completion()
            }
            template.updateSections([CPListSection(items: [retry]), CPListSection(items: browseItems(library, includesServerLists: false))])
        case .loading:
            break
        }
    }

    /// The ways in below the shelves; Downloaded only when there are some.
    private func browseItems(_ library: (client: AudiobookshelfClient, id: String), includesServerLists: Bool) -> [CPListItem] {
        var items: [CPListItem] = []
        if includesServerLists {
            items += [
                linkItem("All Books", systemImage: "books.vertical") { [weak self] in
                    self?.pushBooks(title: "All Books", library, sort: .title, filter: nil)
                },
                linkItem("Authors", systemImage: "person.2") { [weak self] in self?.pushAuthors(library) },
                linkItem("Series", systemImage: "rectangle.stack") { [weak self] in self?.pushSeries(library) },
            ]
        }
        if !model.bookDownloads.books.isEmpty {
            items.append(linkItem("Downloaded", systemImage: "arrow.down.circle") { [weak self] in self?.pushDownloadedBooks(library.client) })
        }
        return items
    }

    // MARK: - Lists

    private func pushBooks(
        title: String, _ library: (client: AudiobookshelfClient, id: String),
        sort: AudiobookshelfClient.Sort, filter: AudiobookshelfClient.BookFilter?
    ) {
        let list = AudiobookListModel(client: library.client, libraryID: library.id, sort: sort, filter: filter)
        models.append(list)
        pushLoaded(
            title: title,
            load: {
                await list.load()
                // As many as the car will show.
                while list.hasMore, list.books.count < Self.maxItems, list.loadMoreError == nil {
                    let before = list.books.count
                    await list.loadMore()
                    if list.books.count == before { break }
                }
            },
            state: { list.state },
            sections: { [weak self] books in
                guard let self else { return [] }
                return [CPListSection(items: books.prefix(Self.maxItems).map { self.bookItem($0, client: library.client) })]
            }
        )
    }

    private func pushAuthors(_ library: (client: AudiobookshelfClient, id: String)) {
        let authors = AudiobookAuthorsModel(client: library.client, libraryID: library.id)
        models.append(authors)
        pushLoaded(
            title: "Authors", load: { await authors.load() }, state: { authors.state },
            sections: { [weak self] all in
                guard let self else { return [] }
                let items = all.prefix(Self.maxItems).map { author in
                    self.linkItem(
                        author.name, detail: author.bookCount > 0 ? "\(author.bookCount) \(author.bookCount == 1 ? "book" : "books")" : nil,
                        systemImage: "person"
                    ) { [weak self] in self?.pushBooks(title: author.name, library, sort: .title, filter: .author(author.id)) }
                }
                return [CPListSection(items: Array(items))]
            }
        )
    }

    private func pushSeries(_ library: (client: AudiobookshelfClient, id: String)) {
        let series = AudiobookSeriesModel(client: library.client, libraryID: library.id)
        models.append(series)
        pushLoaded(
            title: "Series",
            load: {
                await series.load()
                while series.hasMore, series.series.count < Self.maxItems, series.loadMoreError == nil {
                    let before = series.series.count
                    await series.loadMore()
                    if series.series.count == before { break }
                }
            },
            state: { series.state },
            sections: { [weak self] all in
                guard let self else { return [] }
                let items = all.prefix(Self.maxItems).map { entry in
                    self.linkItem(
                        entry.name, detail: entry.books.isEmpty ? nil : "\(entry.books.count) \(entry.books.count == 1 ? "book" : "books")",
                        systemImage: "rectangle.stack"
                    ) { [weak self] in self?.pushBooks(title: entry.name, library, sort: .sequence, filter: .series(entry.id)) }
                }
                return [CPListSection(items: Array(items))]
            }
        )
    }

    private func pushDownloadedBooks(_ client: AudiobookshelfClient) {
        let items = model.bookDownloads.newestFirst.prefix(Self.maxItems).map { bookItem($0.summary, client: client) }
        let template = CPListTemplate(title: "Downloaded", sections: [CPListSection(items: Array(items))])
        template.emptyViewTitleVariants = ["No Downloaded Books"]
        interfaceController.pushTemplate(template, animated: true, completion: nil)
    }

    // MARK: - A book

    private func bookItem(_ book: BookSummary, client: AudiobookshelfClient) -> CPListItem {
        let length = book.duration > 0
            ? Duration.seconds(book.duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) : nil
        let detail = [book.author, length].compactMap { $0 }.joined(separator: " · ")
        let item = CPListItem(
            text: book.title.isEmpty ? "Untitled" : book.title, detailText: detail.isEmpty ? nil : detail,
            image: UIImage(systemName: "book.closed")
        )
        // CarPlay shows a spinner on the row until the book has started.
        item.handler = { [weak self] _, completion in
            Task {
                await self?.play(book)
                completion()
            }
        }
        if book.hasCover {
            let pixels = Int(CPListItem.maximumImageSize.width * interfaceController.carTraitCollection.displayScale)
            Task {
                if let image = await BookCoverLoader.shared.image(for: book.id, pixels: pixels, client: client) {
                    item.setImage(image)
                }
            }
        }
        return item
    }

    /// Opens the book (from the device's copy when it can't reach the server)
    /// and plays it from where it was, then shows Now Playing; or says why not.
    private func play(_ summary: BookSummary) async {
        guard let client = model.audiobooks.client else { return }
        let downloads = model.bookDownloads
        let detail = AudiobookDetailModel(client: client, itemID: summary.id, offlineCopy: { downloads.downloadedBook(summary.id) })
        await detail.load()
        guard let book = detail.book else {
            if case .failed(let message) = detail.state { showAlert(message) }
            return
        }
        let engine = model.books
        if engine.book?.id == book.id { engine.play() } else { engine.play(book) }
        showNowPlaying()
    }
}
