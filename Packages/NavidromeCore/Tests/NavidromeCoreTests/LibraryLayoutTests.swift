import Foundation
import Testing
@testable import NavidromeCore

struct LibraryLayoutTests {
    @Test func theUsualItemsAreShownByDefaultInOrder() {
        let layout = LibraryLayout()
        // Carousels are shown too (they start collapsed, which the screen keeps).
        #expect(layout.shown == LibraryFeature.allCases)
        #expect(layout.groups == [
            .carousel(.recentlyAdded), .carousel(.recentlyPlayed), .carousel(.spinItBack), .carousel(.theShelf),
            .mixes([.randomMix, .ratedShuffle, .spinTheDial]),
            .links([.artists, .albums, .playlists, .favorites, .genres, .radio, .downloads, .history, .wishlist]),
        ])
    }

    @Test func eachCarouselShownIsItsOwnSection() {
        var layout = LibraryLayout()
        layout.setShown(.recentlyAdded, true)
        layout.setShown(.recentlyPlayed, true)
        layout.setShown(.spinItBack, true)
        layout.setShown(.theShelf, true)
        #expect(layout.groups.prefix(5) == [
            .carousel(.recentlyAdded), .carousel(.recentlyPlayed), .carousel(.spinItBack), .carousel(.theShelf), .mixes([.randomMix, .ratedShuffle, .spinTheDial]),
        ])
    }

    @Test func hiddenItemsAreLeftOut() {
        var layout = LibraryLayout()
        layout.setShown(.recentlyAdded, true)
        layout.setShown(.radio, false)
        layout.setShown(.randomMix, false)
        layout.setShown(.ratedShuffle, false)
        layout.setShown(.spinTheDial, false)
        #expect(!layout.shown.contains(.radio))
        #expect(layout.groups.first == .carousel(.recentlyAdded))
        // The three carousels, then the links that are left.
        #expect(layout.groups.count == 4)
    }

    @Test func linksMovedFirstAreGroupedBeforeTheRest() {
        var layout = LibraryLayout()
        layout.setShown(.recentlyAdded, true)
        // Artists and Albums to the top; Recently Added after them.
        layout.move(fromOffsets: IndexSet([6, 7]), toOffset: 0)
        #expect(layout.shown.prefix(3) == [.artists, .albums, .recentlyAdded])
        #expect(layout.groups.prefix(3) == [.links([.artists, .albums]), .carousel(.recentlyAdded), .carousel(.recentlyPlayed)])
    }

    @Test func itsSavedAndRestored() throws {
        var layout = LibraryLayout()
        layout.setShown(.history, false)
        layout.move(fromOffsets: IndexSet([5]), toOffset: 0)
        let restored = try JSONDecoder().decode(LibraryLayout.self, from: JSONEncoder().encode(layout))
        #expect(restored == layout)
    }

    @Test func aSavedLayoutFromAnotherVersionStillWorks() throws {
        // Unknown "podcasts", a repeated "albums", and no Recently Played, Spin It
        // Back, Mix My Cuts, favorites, genres, history or wishlist (added later).
        let saved = """
        {"entries":[{"item":"albums","isShown":true},{"item":"podcasts","isShown":true},
        {"item":"artists","isShown":false},{"item":"albums","isShown":false},{"item":"recentlyAdded","isShown":true},
        {"item":"randomMix","isShown":true},{"item":"playlists","isShown":true},{"item":"radio","isShown":true},
        {"item":"downloads","isShown":true}]}
        """
        let layout = try JSONDecoder().decode(LibraryLayout.self, from: Data(saved.utf8))
        // New items go in their usual place: the carousels after Recently Added,
        // Mix My Cuts after Random Mix, Favorites and Genres after Playlists,
        // History and Wishlist after Downloaded. New items arrive shown; a saved
        // choice for one (Recently Added here, Artists hidden) is kept.
        #expect(layout.entries.map(\.item) == [
            .albums, .artists, .recentlyAdded, .recentlyPlayed, .spinItBack, .theShelf, .randomMix, .ratedShuffle, .spinTheDial,
            .playlists, .favorites, .genres, .radio, .downloads, .history, .wishlist,
        ])
        #expect(layout.entries.first?.isShown == true)
        #expect(layout.entries[1].isShown == false)
        #expect(layout.entries.allSatisfy { [.recentlyPlayed, .spinItBack, .theShelf, .ratedShuffle, .spinTheDial, .favorites, .genres, .history, .wishlist].contains($0.item) ? $0.isShown : true })
    }

    @Test func unreadableSavedLayoutFallsBackToTheDefault() throws {
        let layout = try JSONDecoder().decode(LibraryLayout.self, from: Data(#"{"entries":"nonsense"}"#.utf8))
        #expect(layout == LibraryLayout())
    }

    @MainActor
    @Test func theModelSavesAndResets() {
        let defaults = UserDefaults(suiteName: "LibraryLayoutTests-\(UUID().uuidString)")!
        let model = LibraryLayoutModel(defaults: defaults)
        model.layout.setShown(.genres, false)
        #expect(LibraryLayoutModel(defaults: defaults).layout.shown.contains(.genres) == false)
        model.reset()
        #expect(LibraryLayoutModel(defaults: defaults).layout == LibraryLayout())
    }

    @Test func favoritesComeFromGetStarred2() async throws {
        let transport = try FakeTransport(fixture: "getStarred2")
        let favorites = try await TestServer.client(transport).favorites()
        #expect(favorites.artists.map(\.id) == ["ar-1"])
        #expect(favorites.albums.map(\.id) == ["al-1"])
        #expect(favorites.songs.map(\.id) == ["so-1", "so-3"])
        #expect(favorites.songs.allSatisfy { $0.isStarred })
        // When each was favorited, for Recently Favorited.
        #expect(favorites.songs.map(\.starredAt) == [MediaDates.date("2026-01-04T10:00:00Z"), MediaDates.date("2026-01-05T10:00:00Z")])
        #expect(favorites.albums.first?.starredAt == MediaDates.date("2026-01-03T10:00:00Z"))
        #expect(favorites.artists.first?.starredAt == MediaDates.date("2026-01-02T10:00:00Z"))
        let url = try #require(await transport.requests.first?.url)
        #expect(url.path.hasSuffix("getStarred2"))
    }

    @Test func noFavoritesIsEmpty() async throws {
        let transport = FakeTransport(.json(TestServer.ok))
        let favorites = try await TestServer.client(transport).favorites()
        #expect(favorites == SearchResult())
    }
}
