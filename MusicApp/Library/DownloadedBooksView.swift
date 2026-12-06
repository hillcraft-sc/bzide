import NavidromeCore
import SwiftUI

/// Books saved on this iPhone, which open and play without the server.
struct DownloadedBooksView: View {
    let client: AudiobookshelfClient
    let engine: AudiobookEngine
    let downloads: BookDownloadManager

    var body: some View {
        List {
            Section {
                ForEach(downloads.newestFirst) { saved in
                    BookLink(client: client, book: saved.summary, engine: engine, downloads: downloads)
                        .swipeActions {
                            Button("Remove", systemImage: "trash", role: .destructive) { downloads.remove(saved.id) }
                        }
                }
            } footer: {
                if downloads.totalBytes > 0 {
                    Text("\(downloads.totalBytes.formatted(.byteCount(style: .file))) on this iPhone")
                }
            }
            .themedRows(grouped: true)
        }
        .themedList(grouped: true)
        .navigationTitle("Downloaded")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if downloads.books.isEmpty {
                ContentUnavailableView("No Downloaded Books", systemImage: "arrow.down.circle",
                                       description: Text("Open a book and tap Download to listen without a connection."))
            }
        }
    }
}
