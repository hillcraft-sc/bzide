import Foundation

/// The Shelf: albums you own but haven't played, offered a few at a time
/// ("you've owned this since 2019 and never played it"). Needs no outside
/// service: it uses the server's play counts and dates and the plays
/// recorded on this iPhone (Gitea #53).
public enum TheShelf {
    public static let count = 15
    static let perArtist = 2

    /// The picks from the whole album list, the same all day and different
    /// tomorrow, at most two per artist.
    ///
    /// - Parameters:
    ///   - localPlays: when each album (by id) was last played from this
    ///     iPhone's history, which covers plays the server wasn't told about.
    ///   - yearsAway: with a number, albums not played for that many years
    ///     count too; `0` means never played only.
    public static func picks(
        from albums: [Album], localPlays: [String: Date] = [:], yearsAway: Int = 0,
        now: Date, calendar: Calendar = .current
    ) -> [Album] {
        // A server that never says what was played can't tell us what wasn't.
        // Without any plays at all, every album would look unplayed.
        let knowsPlays = !localPlays.isEmpty
            || albums.contains { ($0.details.playCount ?? 0) > 0 || $0.details.lastPlayed != nil }
        guard knowsPlays else { return [] }

        let cutoff = yearsAway > 0 ? calendar.date(byAdding: .year, value: -yearsAway, to: now) : nil
        let day = calendar.ordinality(of: .day, in: .era, for: now) ?? 0
        let eligible = albums.filter { isOnTheShelf($0, lastLocalPlay: localPlays[$0.id], cutoff: cutoff) }

        var byArtist: [String: Int] = [:]
        var picks: [Album] = []
        for album in eligible.sorted(by: { SpinItBack.jitter($0.id, day: day) > SpinItBack.jitter($1.id, day: day) }) {
            let artist = album.artistID ?? album.artist ?? album.id
            guard byArtist[artist, default: 0] < perArtist else { continue }
            byArtist[artist, default: 0] += 1
            picks.append(album)
            if picks.count == count { break }
        }
        return picks
    }

    /// Never played, or (with a `cutoff`) last played before it.
    static func isOnTheShelf(_ album: Album, lastLocalPlay: Date?, cutoff: Date?) -> Bool {
        let lastPlayed = [album.details.lastPlayed, lastLocalPlay].compactMap { $0 }.max()
        if let lastPlayed {
            guard let cutoff else { return false }
            return lastPlayed < cutoff
        }
        return (album.details.playCount ?? 0) == 0
    }

    /// When each album was last played from this iPhone, from its history.
    public static func lastLocalPlays(_ entries: [PlayHistoryEntry]) -> [String: Date] {
        var latest: [String: Date] = [:]
        for entry in entries {
            guard let albumID = entry.song.albumID else { continue }
            latest[albumID] = max(latest[albumID] ?? .distantPast, entry.playedAt)
        }
        return latest
    }
}
