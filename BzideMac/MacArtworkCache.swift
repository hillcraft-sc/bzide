import AppKit
import NavidromeCore
import SwiftUI

/// Cover art for the Mac screens and Control Center: memory first, then disk
/// (`CoverArtStore`), then the server. Keyed by cover art id and size, not URL:
/// every URL carries a fresh auth salt. Like the iPhone's `ArtworkCache`, minus
/// downloads (the Mac app has none yet) and radio logos.
final class MacArtworkCache {
    private let client: SubsonicClient
    private let store: CoverArtStore
    /// Decoded images, limited by their memory so a long scroll can't grow it
    /// without bound.
    private let images: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 80 * 1024 * 1024
        return cache
    }()
    /// One load per image, however many rows ask for it at once.
    private var inFlight: [NSString: Task<Data?, Never>] = [:]

    /// Artwork URLs contain a reusable auth token, so responses must not land
    /// in the shared on-disk URL cache.
    private static let session = URLSession(configuration: .ephemeral)

    init(client: SubsonicClient, store: CoverArtStore) {
        self.client = client
        self.store = store
    }

    /// The cache on disk, in the app's own container.
    static func standard(client: SubsonicClient) -> MacArtworkCache {
        let base = URL.cachesDirectory.appending(path: "Bzide")
        let store = CoverArtStore(cacheDirectory: base.appending(path: "CoverArt"), pinnedDirectory: base.appending(path: "PinnedCoverArt"))
        return MacArtworkCache(client: client, store: store)
    }

    /// `pixels` is the longest side wanted; the server scales the image down.
    func image(for coverArtID: String, pixels: Int) async -> NSImage? {
        let key = "\(coverArtID)@\(pixels)" as NSString
        if let cached = images.object(forKey: key) { return cached }
        let task: Task<Data?, Never>
        if let running = inFlight[key] {
            task = running
        } else {
            task = Task { [client, store] in await Self.load(coverArtID, pixels: pixels, client: client, store: store) }
            inFlight[key] = task
        }
        let data = await task.value
        inFlight[key] = nil
        guard let data, let image = NSImage(data: data) else { return nil }
        images.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height) * 4)
        return image
    }

    /// Disk, then server; if the server can't be reached, any size on disk.
    @concurrent
    private static func load(_ id: String, pixels: Int, client: SubsonicClient, store: CoverArtStore) async -> Data? {
        if let data = store.image(id: id, pixels: pixels) { return data }
        if let data = await fetch(id, pixels: pixels, client: client) {
            store.save(data, id: id, pixels: pixels)
            return data
        }
        return store.anyImage(id: id)
    }

    @concurrent
    private static func fetch(_ id: String, pixels: Int, client: SubsonicClient) async -> Data? {
        guard let url = try? client.coverArtURL(id: id, size: pixels),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              response.mimeType?.hasPrefix("image/") == true
        else { return nil }
        return data
    }
}

extension EnvironmentValues {
    @Entry var artworkCache: MacArtworkCache?
}

/// A square cover, or a music note while it loads or when there isn't one.
/// Decorative: the row it sits in says what it is.
struct MacArtworkView: View {
    let coverArtID: String?
    let side: CGFloat
    @Environment(\.artworkCache) private var cache
    @Environment(\.displayScale) private var scale
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
                Image(systemName: "music.note").foregroundStyle(.secondary).font(.system(size: side * 0.4))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side > 100 ? 8 : 4))
        .accessibilityHidden(true)
        .task(id: coverArtID) {
            image = nil
            guard let coverArtID, let cache else { return }
            image = await cache.image(for: coverArtID, pixels: Int(side * scale))
        }
    }
}
