import NavidromeCore
import SwiftUI
import UIKit

/// Fetches book covers from the Audiobookshelf server, which wants a login
/// header, and keeps them in memory (nothing on disk, like the other covers).
@MainActor
final class BookCoverLoader {
    static let shared = BookCoverLoader()
    private let cache = NSCache<NSString, UIImage>()
    private let transport = URLSessionTransport()

    /// Where a downloaded book's saved cover is, if it has one.
    var localCover: (@MainActor (String) -> URL?)?

    /// A saved cover first (it works offline), else the server's.
    func image(for itemID: String, pixels: Int, client: AudiobookshelfClient) async -> UIImage? {
        let key = "\(itemID)@\(pixels)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let image: UIImage?
        if let file = localCover?(itemID), let saved = UIImage(contentsOfFile: file.path(percentEncoded: false)) {
            image = saved
        } else if let data = await data(for: itemID, pixels: pixels, client: client) {
            image = UIImage(data: data)
        } else {
            image = nil
        }
        guard let image else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    /// The cover as the server sends it.
    func data(for itemID: String, pixels: Int, client: AudiobookshelfClient) async -> Data? {
        guard let url = client.coverURL(for: itemID, width: pixels) else { return nil }
        var request = URLRequest(url: url)
        // The login that doesn't expire: a cover may be asked for long after
        // the last request that refreshed the short one.
        request.setValue(await client.streamAuthorizationHeader(), forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await transport.data(for: request), response.statusCode == 200 else { return nil }
        return data
    }
}

struct BookCoverView: View {
    let client: AudiobookshelfClient
    let book: BookSummary
    let side: CGFloat

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "book.closed").foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: side > 100 ? 12 : 6))
        .accessibilityHidden(true)
        .task(id: book.id) {
            guard book.hasCover else { return }
            image = await BookCoverLoader.shared.image(for: book.id, pixels: Int(side * displayScale), client: client)
        }
    }
}
