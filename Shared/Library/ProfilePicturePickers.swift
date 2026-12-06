import Contacts
import ContactsUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

#if canImport(UIKit)
/// Shows Apple's contact picker so the user can pick their own card for a
/// profile picture. Only the picked contact's photo reaches the app, so no
/// Contacts permission is needed. Contacts without a photo can't be picked.
///
/// Presented with UIKit: the contact picker misbehaves inside a SwiftUI sheet.
@MainActor
final class ContactPhotoPicker: NSObject, CNContactPickerDelegate {
    private let completion: (Data?) -> Void
    /// Kept alive while the picker is up; the picker holds its delegate weakly.
    private static var current: ContactPhotoPicker?

    private init(completion: @escaping (Data?) -> Void) {
        self.completion = completion
    }

    /// Calls `completion` with the photo (`nil` if cancelled or it has none).
    static func present(completion: @escaping (Data?) -> Void) {
        let picker = CNContactPickerViewController()
        picker.predicateForEnablingContact = NSPredicate(format: "imageDataAvailable == true")
        let handler = ContactPhotoPicker(completion: completion)
        current = handler
        picker.delegate = handler
        guard let presenter = topViewController() else {
            current = nil
            completion(nil)
            return
        }
        presenter.present(picker, animated: true)
    }

    // The picker may call its delegate off the main actor; the photo is read
    // there and handed over.
    nonisolated func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
        let full = contact.isKeyAvailable(CNContactImageDataKey) ? contact.imageData : nil
        let thumbnail = contact.isKeyAvailable(CNContactThumbnailImageDataKey) ? contact.thumbnailImageData : nil
        let photo = full ?? thumbnail
        Task { @MainActor in Self.finish(with: photo) }
    }

    nonisolated func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
        Task { @MainActor in Self.finish(with: nil) }
    }

    private static func finish(with photo: Data?) {
        current?.completion(photo)
        current = nil
    }

    private static func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
#else
/// Shows Apple's contact picker so the user can pick their own card for a
/// profile picture. Only the picked contact's photo reaches the app, so no
/// Contacts permission is needed. Contacts without a photo can't be picked.
@MainActor
final class ContactPhotoPicker: NSObject, CNContactPickerDelegate {
    private let completion: (Data?) -> Void
    private let picker = CNContactPicker()
    /// Kept alive while the picker is up; the picker holds its delegate weakly.
    private static var current: ContactPhotoPicker?

    private init(completion: @escaping (Data?) -> Void) {
        self.completion = completion
    }

    /// Calls `completion` with the photo (`nil` if cancelled or it has none).
    static func present(completion: @escaping (Data?) -> Void) {
        guard let view = NSApplication.shared.keyWindow?.contentView else {
            completion(nil)
            return
        }
        let handler = ContactPhotoPicker(completion: completion)
        current = handler
        // The Mac's picker can't grey out contacts without a photo; one without gives nothing.
        handler.picker.delegate = handler
        handler.picker.showRelative(to: CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1), of: view, preferredEdge: .minY)
    }

    nonisolated func contactPicker(_ picker: CNContactPicker, didSelect contact: CNContact) {
        let full = contact.isKeyAvailable(CNContactImageDataKey) ? contact.imageData : nil
        let thumbnail = contact.isKeyAvailable(CNContactThumbnailImageDataKey) ? contact.thumbnailImageData : nil
        let photo = full ?? thumbnail
        Task { @MainActor in Self.finish(with: photo) }
    }

    nonisolated func contactPickerDidClose(_ picker: CNContactPicker) {
        // After `didSelect`, `finish` has already run; this only matters for a cancel.
        Task { @MainActor in Self.finish(with: nil) }
    }

    private static func finish(with photo: Data?) {
        current?.completion(photo)
        current = nil
    }
}
#endif

/// Picked pictures are cropped to a centered square and shrunk before they're
/// saved: a profile picture never needs more.
enum ProfilePictureSizer {
    static let side = 480

    /// JPEG data, or `nil` if the image can't be read.
    static func profileJPEG(from data: Data) -> Data? {
        guard let image = PlatformImage(data: data), let source = image.cgImageValue, source.width > 0, source.height > 0 else { return nil }
        let shorter = min(source.width, source.height)
        // The centered square, at the picture's own size.
        let crop = CGRect(x: (source.width - shorter) / 2, y: (source.height - shorter) / 2, width: shorter, height: shorter)
        guard let square = source.cropping(to: crop) else { return nil }
        return PlatformImage(cgImage: square).encoded(.jpeg(quality: 0.85), longestSide: side)
    }
}
