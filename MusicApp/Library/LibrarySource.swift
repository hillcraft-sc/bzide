import NavidromeCore
import SwiftUI

/// Which library the Library tab shows. Audiobooks only appear once an
/// Audiobookshelf server is connected (Settings > Audiobooks).
enum LibrarySource: String, CaseIterable {
    case music, audiobooks

    static let storageKey = "librarySource"

    var title: String {
        switch self {
        case .music: "Music"
        case .audiobooks: "Audiobooks"
        }
    }
}

/// The Music | Audiobooks switch, the first row of the Library tab.
struct LibrarySourcePicker: View {
    @AppStorage(LibrarySource.storageKey) private var source = LibrarySource.music

    var body: some View {
        Picker("Library", selection: $source) {
            ForEach(LibrarySource.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }
}

/// The Library tab's first screen: music, or audiobooks when they're chosen
/// and a server is connected.
struct LibraryHome: View {
    let model: AppModel
    let library: Library
    @AppStorage(LibrarySource.storageKey) private var source = LibrarySource.music

    var body: some View {
        if model.audiobooks.isConnected, source == .audiobooks {
            AudiobookLibraryView(connection: model.audiobooks, engine: model.books, downloads: model.bookDownloads)
        } else {
            LibraryView(model: model, library: library)
        }
    }
}
