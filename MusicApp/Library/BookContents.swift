import NavidromeCore
import SwiftUI

/// One bookmarks list per book and server login, shared by the book's screen
/// and the player, so a bookmark added in one shows in the other at once.
@MainActor
final class BookmarksCache {
    static let shared = BookmarksCache()
    private var models: [String: AudiobookBookmarksModel] = [:]
    /// Bookmarks made offline, shared by every book's list. Set by the app.
    var outbox = BookmarkOutbox()

    /// Reads every list again (after waiting bookmarks have been sent).
    func reloadAll() async {
        for model in Array(models.values) { await model.load() }
    }

    func model(client: AudiobookshelfClient, itemID: String) -> AudiobookBookmarksModel {
        // A new sign-in makes a new client, so another account never sees these.
        let key = "\(ObjectIdentifier(client).hashValue)#\(itemID)"
        if let model = models[key] { return model }
        let model = AudiobookBookmarksModel(client: client, itemID: itemID, outbox: outbox)
        models[key] = model
        return model
    }
}

/// The chapters of a book; a tap plays from one.
struct BookChaptersSection: View {
    let book: Book
    let engine: AudiobookEngine

    var body: some View {
        Section("Chapters") {
            ForEach(book.chapters) { chapter in
                Button {
                    engine.play(book, from: chapter.start)
                } label: {
                    HStack {
                        // A symbol as well as emphasis: the current chapter isn't marked by color alone.
                        if engine.book?.id == book.id, engine.currentChapter?.id == chapter.id {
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

/// A book's bookmarks: tap to play from one, swipe to delete, long-press to rename.
struct BookBookmarksSection: View {
    let book: Book
    let engine: AudiobookEngine
    let model: AudiobookBookmarksModel
    @State private var renaming: Bookmark?
    @State private var newTitle = ""

    var body: some View {
        Section("Bookmarks") {
            if let message = model.errorMessage {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
            if model.bookmarks.isEmpty {
                Text("No bookmarks yet. Add one from the player.").foregroundStyle(.secondary)
            }
            ForEach(model.bookmarks) { bookmark in
                Button {
                    engine.play(book, from: bookmark.time)
                } label: {
                    HStack {
                        Text(bookmark.title.isEmpty ? "Bookmark" : bookmark.title)
                        Spacer()
                        // Not by color alone: an icon says it hasn't reached the server yet.
                        if model.isWaiting(bookmark) {
                            Image(systemName: "icloud.slash").foregroundStyle(.secondary).accessibilityLabel("Waiting to send")
                        }
                        Text(bookTimeText(bookmark.time)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Plays from \(bookTimeSpoken(bookmark.time))")
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { Task { await model.delete(bookmark) } }
                }
                .contextMenu {
                    Button("Rename", systemImage: "pencil") {
                        newTitle = bookmark.title
                        renaming = bookmark
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { Task { await model.delete(bookmark) } }
                }
                .accessibilityAction(named: "Rename") {
                    newTitle = bookmark.title
                    renaming = bookmark
                }
                .accessibilityAction(named: "Delete") { Task { await model.delete(bookmark) } }
            }
        }
        .themedRows(grouped: true)
        .alert("Rename Bookmark", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newTitle)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                if let renaming { Task { await model.rename(renaming, to: newTitle) } }
            }
        }
        .task { await model.load() }
    }
}

/// Chapters and bookmarks while a book plays, opened from the player.
struct BookContentsSheet: View {
    let book: Book
    let engine: AudiobookEngine
    let model: AudiobookBookmarksModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                BookBookmarksSection(book: book, engine: engine, model: model)
                if !book.chapters.isEmpty { BookChaptersSection(book: book, engine: engine) }
            }
            .themedList(grouped: true)
            .navigationTitle(book.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
