import NavidromeCore
import SwiftUI

/// A cover image at a size, loaded from the library's artwork cache.
struct MacCover: View {
    let library: Library
    let coverArtID: String?
    var corner: CGFloat = 6
    var placeholder = "music.note"

    @Environment(\.displayScale) private var displayScale
    @State private var image: PlatformImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle().fill(.quaternary)
                if let image {
                    Image(platformImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: placeholder).font(.title).foregroundStyle(.tertiary)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
            .task(id: "\(coverArtID ?? "")|\(Int(proxy.size.width * displayScale))") {
                guard let coverArtID else { image = nil; return }
                let pixels = max(64, Int(proxy.size.width * displayScale))
                if let loaded = await library.artwork.image(for: coverArtID, pixels: pixels), !Task.isCancelled {
                    image = loaded
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.rect(cornerRadius: corner))
        .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(.primary.opacity(0.1)))
    }
}
