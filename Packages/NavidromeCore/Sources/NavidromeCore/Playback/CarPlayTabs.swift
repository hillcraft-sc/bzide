import Foundation

/// The tabs Bzide offers in CarPlay. A car shows only as many as it allows,
/// from the first, so their order is a setting (Settings > CarPlay > Tab Order).
public enum CarPlayTab: String, Codable, CaseIterable, Sendable, Identifiable {
    case recents, library, radio, audiobooks

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .recents: "Recents"
        case .library: "Library"
        case .radio: "Radio"
        case .audiobooks: "Audiobooks"
        }
    }

    /// The music tabs together, then the audiobooks.
    public static let defaultOrder: [CarPlayTab] = [.recents, .library, .radio, .audiobooks]

    /// The saved order, made complete: repeats dropped, and a tab the saved
    /// order lacks (one added by a newer version) put at the end. With
    /// `available`, only those (Audiobooks needs a server; the music tabs need
    /// a music library).
    public static func arranged(_ saved: [CarPlayTab], available: Set<CarPlayTab> = Set(CarPlayTab.allCases)) -> [CarPlayTab] {
        var seen = Set<CarPlayTab>()
        let complete = (saved + defaultOrder).filter { seen.insert($0).inserted }
        return complete.filter(available.contains)
    }
}
