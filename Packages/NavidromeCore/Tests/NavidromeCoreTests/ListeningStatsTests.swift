import Foundation
import Testing
@testable import NavidromeCore

struct ListeningStatsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }
    /// 2026-07-14 12:00 UTC (a whole number of days, plus 12 hours, after the epoch).
    private let now = Date(timeIntervalSince1970: 20_648 * 86_400 + 12 * 3_600)
    private let day: TimeInterval = 86_400

    private func play(_ title: String, artist: String = "Band", album: String = "Album", albumID: String = "al-1",
                      seconds: Int = 200, daysAgo: Double = 0, hour: Int? = nil) -> PlayHistoryEntry {
        var when = now.addingTimeInterval(-daysAgo * day)
        if let hour { when = calendar.startOfDay(for: when).addingTimeInterval(Double(hour) * 3_600) }
        let song = Song(id: title, title: title, album: album, albumID: albumID, artist: artist, duration: seconds)
        return PlayHistoryEntry(song: song, playedAt: when)
    }

    private func make(_ history: [PlayHistoryEntry], albums: [Album] = [], server: Bool = false) -> ListeningStats {
        ListeningStats.make(albums: albums, artistCount: 0, history: history, includeServer: server, now: now, calendar: calendar)
    }

    @Test func libraryCountsAddUp() {
        let albums = [Album(id: "a", name: "A", songCount: 10, duration: 2_400), Album(id: "b", name: "B", songCount: 8, duration: 1_800)]
        let stats = ListeningStats.make(albums: albums, artistCount: 5, history: [], includeServer: false, now: now, calendar: calendar)
        #expect(stats.songCount == 18)
        #expect(stats.albumCount == 2)
        #expect(stats.artistCount == 5)
        #expect(stats.librarySeconds == 4_200)
    }

    @Test func playsPerDayCoversThirtyDaysWithQuietOnes() {
        let stats = make([play("a"), play("b"), play("c", daysAgo: 2), play("old", daysAgo: 60)])
        #expect(stats.playsPerDay.count == ListeningStats.days)
        #expect(stats.playsPerDay.last?.plays == 2)
        #expect(stats.playsPerDay[ListeningStats.days - 3].plays == 1)
        #expect(stats.playsPerDay.map(\.plays).reduce(0, +) == 3)
    }

    @Test func playsPerHourAndBusiestHour() {
        let stats = make([play("a", hour: 8), play("b", hour: 8), play("c", hour: 22)])
        #expect(stats.playsPerHour[8] == 2)
        #expect(stats.busiestHour == 8)
        #expect(make([]).busiestHour == nil)
    }

    @Test func listeningTimeThisWeekAndMonth() {
        let stats = make([play("a", seconds: 100), play("b", seconds: 100, daysAgo: 5), play("c", seconds: 100, daysAgo: 10), play("d", seconds: 100, daysAgo: 40)])
        #expect(stats.secondsThisWeek == 200)
        #expect(stats.secondsThisMonth == 300)
    }

    @Test func topListsFromHistoryAreRankedAndLimited() {
        var history = (0..<3).map { _ in play("x", artist: "Most") }
        history += [play("y", artist: "Some", album: "Other", albumID: "al-2")]
        history += (1...8).map { play("s\($0)", artist: "Solo \($0)", album: "Solo \($0)", albumID: "solo-\($0)") }
        let stats = make(history)
        #expect(stats.topArtists.first == RankedPlays(name: "Most", detail: nil, plays: 3))
        #expect(stats.topArtists.count == ListeningStats.topCount)
        #expect(stats.topAlbums.first?.plays == 3)
        #expect(stats.totalPlays == 12)
    }

    @Test func serverCountsReplaceTheTotalsAndTopLists() {
        var loud = Album(id: "l", name: "Loud", artist: "Band")
        loud.details.playCount = 40
        var quiet = Album(id: "q", name: "Quiet", artist: "Band")
        quiet.details.playCount = 2
        var other = Album(id: "o", name: "Other", artist: "Solo")
        other.details.playCount = 10
        let stats = make([play("a")], albums: [quiet, loud, other], server: true)
        #expect(stats.totalPlays == 52)
        #expect(stats.topAlbums.map(\.name) == ["Loud", "Other", "Quiet"])
        #expect(stats.topArtists.map(\.name) == ["Band", "Solo"])
        #expect(stats.topArtists.first?.plays == 42)
        // Times of day still come from this iPhone's history.
        #expect(stats.playsPerHour.reduce(0, +) == 1)
    }

    @Test func noPlaysIsAllZerosNotACrash() {
        let stats = make([])
        #expect(stats.totalPlays == 0)
        #expect(stats.topArtists.isEmpty)
        #expect(stats.oldestPlay == nil)
    }
}
