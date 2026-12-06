import Foundation

/// Which screen the app opens to, by what is connected. Either server alone is
/// enough: someone may use Bzide only for audiobooks, or only for music.
public enum AppEntry: Sendable, Equatable {
    /// Nothing is connected: asks what to connect.
    case welcome
    /// A music server is connected (an audiobook server may be too).
    case music
    /// Only an audiobook server is connected.
    case booksOnly

    public static func screen(hasMusicServer: Bool, hasBookServer: Bool) -> AppEntry {
        if hasMusicServer { return .music }
        return hasBookServer ? .booksOnly : .welcome
    }
}
