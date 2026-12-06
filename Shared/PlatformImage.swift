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

extension PlatformImage {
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
