import SwiftUI

// One name for "a bitmap image" on iPhone and Mac, so the code both apps share
// (artwork caches, covers, Now Playing) doesn't care which it is.
#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage

extension Image {
    init(platformImage: PlatformImage) { self.init(uiImage: platformImage) }
}
#else
import AppKit
typealias PlatformImage = NSImage

extension Image {
    init(platformImage: PlatformImage) { self.init(nsImage: platformImage) }
}
#endif

nonisolated extension PlatformImage {
    /// The image's size in pixels, whatever the scale it was loaded at.
    var pixelSize: CGSize {
        #if canImport(UIKit)
        CGSize(width: size.width * scale, height: size.height * scale)
        #else
        if let rep = representations.first { return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh) }
        return size
        #endif
    }
}

nonisolated extension PlatformImage {
    /// Decoded now, off the main thread, rather than the first time it's drawn
    /// (which would hitch scrolling). A Mac decodes lazily on its own.
    func preparedForDisplay() -> PlatformImage {
        #if canImport(UIKit)
        preparingForDisplay() ?? self
        #else
        self
        #endif
    }

    enum Encoding {
        case png
        case jpeg(quality: Double)
    }

    /// PNG or JPEG data no bigger than `pixels` on its longest side (smaller
    /// images stay their size), or `nil` if it can't be drawn.
    func encoded(_ encoding: Encoding, longestSide pixels: Int) -> Data? {
        let pixelSize = self.pixelSize
        let longest = max(pixelSize.width, pixelSize.height)
        guard longest > 0 else { return nil }
        let scale = min(1, CGFloat(pixels) / longest)
        let target = CGSize(width: (pixelSize.width * scale).rounded(), height: (pixelSize.height * scale).rounded())
        #if canImport(UIKit)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let drawn = UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
        switch encoding {
        case .png: return drawn.pngData()
        case .jpeg(let quality): return drawn.jpegData(compressionQuality: quality)
        }
        #else
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(target.width), pixelsHigh: Int(target.height), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        draw(in: NSRect(origin: .zero, size: target))
        NSGraphicsContext.restoreGraphicsState()
        switch encoding {
        case .png: return rep.representation(using: .png, properties: [:])
        case .jpeg(let quality): return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
        }
        #endif
    }

    /// The memory the decoded bitmap takes, for a cache's cost limit.
    var memoryCost: Int { Int(pixelSize.width * pixelSize.height) * 4 }
}

nonisolated extension PlatformImage {
    var cgImageValue: CGImage? {
        #if canImport(UIKit)
        cgImage
        #else
        cgImage(forProposedRect: nil, context: nil, hints: nil)
        #endif
    }

    /// An image of exactly these pixels, at scale 1.
    convenience init(cgImage: CGImage) {
        #if canImport(UIKit)
        self.init(cgImage: cgImage, scale: 1, orientation: .up)
        #else
        self.init(cgImage: cgImage, size: CGSize(width: cgImage.width, height: cgImage.height))
        #endif
    }
}
