import NavidromeCore
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// Songs, albums and artists to get: from the radio, from albums with songs
/// missing, and from similar artists. A table; right-click to remove or copy.
struct MacWishlist: View {
    let library: Library
    @State private var selection: Set<UUID> = []

    private var wishlist: Wishlist { library.wishlist }

    private var entries: [WishlistEntry] { wishlist.sections.flatMap(\.entries) }

    var body: some View {
        Group {
            if wishlist.entries.isEmpty {
                ContentUnavailableView("Nothing Yet", systemImage: "tag", description: Text("Songs a radio station plays, an album's missing songs and similar artists you want to get collect here."))
            } else {
                table
            }
        }
        .navigationTitle("Wishlist")
        .toolbar {
            if !wishlist.entries.isEmpty {
                ToolbarItem {
                    Menu("Share", systemImage: "square.and.arrow.up") {
                        ShareLink("Share as Text", item: wishlist.exportText())
                        ShareLink("Share as CSV", item: MacWishlistCSV(text: wishlist.exportCSV()),
                                  preview: SharePreview("Wishlist.csv", image: Image(systemName: "tablecells")))
                    }
                }
            }
        }
        .task { await wishlist.checkLibrary() }
    }

    private var table: some View {
        Table(entries, selection: $selection) {
            TableColumn("Type") { Text($0.kind.sectionTitle).foregroundStyle(.secondary) }
                .width(110)
            TableColumn("Artist", value: \.artist)
            TableColumn("Title") { entry in
                HStack {
                    Text(entry.kind == .artist ? "" : entry.title)
                    if wishlist.found[entry.id] != nil {
                        Label("In your library", systemImage: "checkmark.circle.fill")
                            .labelStyle(.iconOnly).foregroundStyle(.green)
                    }
                }
            }
            TableColumn("Heard") { entry in
                Text(entry.station ?? entry.album ?? "").foregroundStyle(.secondary)
            }
            TableColumn("Added") { Text($0.heardAt.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary) }
                .width(110)
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            let chosen = entries.filter { ids.contains($0.id) }
            if let first = chosen.first, case .song(let song) = wishlist.found[first.id] {
                Button("Play", systemImage: "play.fill") { library.engine.play(songs: [song]) }
            }
            Button("Copy", systemImage: "doc.on.doc") {
                Clipboard.copy(chosen.map(\.text).joined(separator: "\n"))
            }
            if let url = chosen.first?.musicBrainzURL {
                Link("Open on MusicBrainz", destination: url)
            }
            Button("Remove", systemImage: "trash", role: .destructive) {
                for entry in chosen { wishlist.remove(entry.id) }
            }
        }
    }
}

/// The list as a CSV file for the share menu.
private struct MacWishlistCSV: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }
            .suggestedFileName("Wishlist.csv")
    }
}
