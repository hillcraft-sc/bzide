// Turns the screenshots from scripts/mac-screenshots.sh into Mac App Store
// images: a headline on Bzide Red, with the window below it, running off the
// bottom edge. The same look as the iPhone set (scripts/compose-screenshots.swift).
//
//   swift scripts/compose-mac-screenshots.swift <screenshots folder>
//
// Saves 2880 x 1800 JPEGs in <screenshots folder>/upload, in App Store order.
// Only Apple frameworks, so nothing to install.

import AppKit

let images: [(file: String, headline: String)] = [
    ("01-player", "Your music,\nyour server"),
    ("02-home", "Your whole library,\nat a glance"),
    ("04-visualizer", "Watch\nthe music"),
    ("05-radio", "Live radio,\ndone right"),
    ("07-themes", "Make it\nyours"),
    ("06-lyrics", "Sing\nalong"),
    ("03-album", "Take it\noffline"),
]

let width = 2880, height = 1800
let backgroundTop = NSColor(red: 0x9B / 255, green: 0x2D / 255, blue: 0x3F / 255, alpha: 1)
let backgroundBottom = NSColor(red: 0x5E / 255, green: 0x1A / 255, blue: 0x27 / 255, alpha: 1)

guard CommandLine.arguments.count > 1 else {
    print("usage: swift scripts/compose-mac-screenshots.swift <screenshots folder>")
    exit(1)
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let upload = folder.appending(path: "upload")
try FileManager.default.createDirectory(at: upload, withIntermediateDirectories: true)

func loadImage(_ url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

for (index, item) in images.enumerated() {
    let url = folder.appending(path: item.file + ".png")
    guard let window = loadImage(url) else {
        print("skipped \(item.file): not found")
        continue
    }
    guard let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else { continue }

    // Background, darkening downward (the context's origin is bottom left).
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [backgroundBottom.cgColor, backgroundTop.cgColor] as CFArray, locations: [0, 1])
    if let gradient {
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: height), options: [])
    }

    // The window: 2400 wide, its top 300 from the top edge, so it ends at the bottom.
    let windowWidth: CGFloat = 2400
    let windowHeight = windowWidth * CGFloat(window.height) / CGFloat(window.width)
    let rect = CGRect(x: (CGFloat(width) - windowWidth) / 2, y: CGFloat(height) - 300 - windowHeight, width: windowWidth, height: windowHeight)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 20), blur: 60, color: CGColor(gray: 0, alpha: 0.5))
    context.draw(window, in: rect)
    context.restoreGState()

    // The headline, centered in the top 300.
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineSpacing = -6
    let text = NSAttributedString(string: item.headline, attributes: [
        .font: NSFont.systemFont(ofSize: 104, weight: .bold),
        .foregroundColor: NSColor.white,
        .paragraphStyle: style,
    ])
    let size = text.boundingRect(with: CGSize(width: CGFloat(width), height: 600), options: [.usesLineFragmentOrigin])
    text.draw(in: CGRect(x: 0, y: CGFloat(height) - 150 - size.height / 2, width: CGFloat(width), height: size.height))
    NSGraphicsContext.restoreGraphicsState()

    guard let composed = context.makeImage() else { continue }
    let name = String(format: "%02d-%@.jpg", index + 1, item.file.split(separator: "-").dropFirst().joined(separator: "-"))
    let data = NSBitmapImageRep(cgImage: composed).representation(using: .jpeg, properties: [.compressionFactor: 0.92])
    try data?.write(to: upload.appending(path: name))
    print(upload.appending(path: name).path)
}
