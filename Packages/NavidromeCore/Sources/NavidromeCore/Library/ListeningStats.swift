import Foundation

/// One bar in a ranking: an artist or an album and how often it was played.
public struct RankedPlays: Sendable, Equatable, Identifiable {
    public var name: String
    /// The artist, for an album.
    public var detail: String?
    public var plays: Int
    public var id: String { name + "\u{1F}" + (detail ?? "") }
}

/// Plays on one day.
public struct DayPlays: Sendable, Equatable, Identifiable {
    public var day: Date
    public var plays: Int
    public var id: Date { day }
}

/// What Stats for Nerds shows (Gitea #54), worked out on the iPhone from the
/// library lists and the play history it already has. Nothing is sent anywhere.
///
/// Plays by day and by hour, and the week and month totals, always come from
/// History on this iPhone: the server keeps no times. With `includesServer`,
/// the totals and the Top lists use the server's play counts instead, which
/// cover every app and all time.
public struct ListeningStats: Sendable, Equatable {
    public static let days = 30
    public static let topCount = 5

    public var songCount: Int
    public var albumCount: Int
    public var artistCount: Int
    public var librarySeconds: Int
    public var includesServer: Bool
    public var totalPlays: Int
    public var secondsThisWeek: Int
    public var secondsThisMonth: Int
    /// The last `days` days, oldest first, quiet days included.
    public var playsPerDay: [DayPlays]
    /// 24 counts, midnight first.
    public var playsPerHour: [Int]
    public var topArtists: [RankedPlays]
    public var topAlbums: [RankedPlays]
    /// Plays that happened before this iPhone's history starts, or can't be
    /// told apart from it, aren't here: how far back History goes.
    public var oldestPlay: Date?

    public static func make(
        albums: [Album], artistCount: Int, history: [PlayHistoryEntry], includeServer: Bool,
        now: Date, calendar: Calendar = .current
    ) -> ListeningStats {
        let today = calendar.startOfDay(for: now)
        var perDay: [Date: Int] = [:]
        var perHour = [Int](repeating: 0, count: 24)
        for entry in history {
            perDay[calendar.startOfDay(for: entry.playedAt), default: 0] += 1
            perHour[calendar.component(.hour, from: entry.playedAt)] += 1
        }
        let dayRange = (0..<days).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }

        let weekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let monthStart = calendar.date(byAdding: .day, value: -(days - 1), to: today) ?? today
        func seconds(since start: Date) -> Int {
            history.filter { $0.playedAt >= start }.reduce(0) { $0 + ($1.song.duration ?? 0) }
        }

        var stats = ListeningStats(
            songCount: albums.reduce(0) { $0 + ($1.songCount ?? 0) },
            albumCount: albums.count,
            artistCount: artistCount,
            librarySeconds: albums.reduce(0) { $0 + ($1.duration ?? 0) },
            includesServer: includeServer,
            totalPlays: history.count,
            secondsThisWeek: seconds(since: weekStart),
            secondsThisMonth: seconds(since: monthStart),
            playsPerDay: dayRange.map { DayPlays(day: $0, plays: perDay[$0] ?? 0) },
            playsPerHour: perHour,
            topArtists: [], topAlbums: [],
            oldestPlay: history.map(\.playedAt).min()
        )
        if includeServer {
            stats.totalPlays = albums.reduce(0) { $0 + ($1.details.playCount ?? 0) }
            stats.topAlbums = ranked(albums.map { ($0.name, $0.artist, $0.details.playCount ?? 0) })
            var byArtist: [String: Int] = [:]
            for album in albums { byArtist[album.artist ?? "", default: 0] += album.details.playCount ?? 0 }
            stats.topArtists = ranked(byArtist.filter { !$0.key.isEmpty }.map { ($0.key, nil, $0.value) })
        } else {
            var byAlbum: [String: (RankedPlays, Int)] = [:]
            var byArtist: [String: Int] = [:]
            for entry in history {
                if let artist = entry.song.artist, !artist.isEmpty { byArtist[artist, default: 0] += 1 }
                guard let album = entry.song.album, !album.isEmpty else { continue }
                let key = (entry.song.albumID ?? album)
                byAlbum[key, default: (RankedPlays(name: album, detail: entry.song.artist, plays: 0), 0)].0.plays += 1
            }
            stats.topAlbums = ranked(byAlbum.values.map { ($0.0.name, $0.0.detail, $0.0.plays) })
            stats.topArtists = ranked(byArtist.map { ($0.key, nil, $0.value) })
        }
        return stats
    }

    /// The most played, ties in name order so the list doesn't shuffle.
    private static func ranked(_ items: [(name: String, detail: String?, plays: Int)]) -> [RankedPlays] {
        items.filter { $0.plays > 0 }
            .sorted { ($0.plays, $1.name) > ($1.plays, $0.name) }
            .prefix(topCount)
            .map { RankedPlays(name: $0.name, detail: $0.detail, plays: $0.plays) }
    }

    /// The busiest hour of the day (0-23), or `nil` with no plays.
    public var busiestHour: Int? {
        guard let most = playsPerHour.max(), most > 0 else { return nil }
        return playsPerHour.firstIndex(of: most)
    }
}
