import Foundation
import Testing
@testable import NavidromeCore

struct CarPlayTabsTests {
    @Test func theDefaultKeepsTheMusicTabsTogetherAndAudiobooksLast() {
        #expect(CarPlayTab.defaultOrder == [.recents, .library, .radio, .audiobooks])
        #expect(StreamingSettings().carPlayTabOrder == CarPlayTab.defaultOrder)
    }

    @Test func aSavedOrderIsKept() {
        #expect(CarPlayTab.arranged([.audiobooks, .library, .recents, .radio]) == [.audiobooks, .library, .recents, .radio])
    }

    @Test func aMissingTabGoesAtTheEndAndRepeatsAreDropped() {
        #expect(CarPlayTab.arranged([.radio, .radio, .library]) == [.radio, .library, .recents, .audiobooks])
        #expect(CarPlayTab.arranged([]) == CarPlayTab.defaultOrder)
    }

    @Test func onlyAvailableTabsAreShownInTheSavedOrder() {
        let order: [CarPlayTab] = [.audiobooks, .radio, .library, .recents]
        #expect(CarPlayTab.arranged(order, available: [.recents, .library, .radio]) == [.radio, .library, .recents])
        #expect(CarPlayTab.arranged(order, available: [.audiobooks]) == [.audiobooks])
    }

    @Test func theOrderSurvivesSavingAndReading() throws {
        var settings = StreamingSettings()
        settings.carPlayTabOrder = [.audiobooks, .library, .recents, .radio]
        let read = try JSONDecoder().decode(StreamingSettings.self, from: JSONEncoder().encode(settings))
        #expect(read.carPlayTabOrder == [.audiobooks, .library, .recents, .radio])
    }

    @Test func settingsSavedBeforeTheOrderExistedGetTheDefault() throws {
        let old = try JSONDecoder().decode(StreamingSettings.self, from: Data(#"{"playWhenCarPlayConnects":true}"#.utf8))
        #expect(old.carPlayTabOrder == CarPlayTab.defaultOrder)
        #expect(old.playWhenCarPlayConnects)
    }

    @Test func anOrderWithAnUnknownTabFallsBackToTheDefault() throws {
        let odd = try JSONDecoder().decode(StreamingSettings.self, from: Data(#"{"carPlayTabOrder":["library","podcasts"]}"#.utf8))
        #expect(odd.carPlayTabOrder == CarPlayTab.defaultOrder)
    }
}
