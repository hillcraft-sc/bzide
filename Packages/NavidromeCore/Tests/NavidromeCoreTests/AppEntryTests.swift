import Testing
@testable import NavidromeCore

struct AppEntryTests {
    @Test func nothingConnectedAsksWhatToConnect() {
        #expect(AppEntry.screen(hasMusicServer: false, hasBookServer: false) == .welcome)
    }

    @Test func aMusicServerAloneOrWithBooksOpensMusic() {
        #expect(AppEntry.screen(hasMusicServer: true, hasBookServer: false) == .music)
        #expect(AppEntry.screen(hasMusicServer: true, hasBookServer: true) == .music)
    }

    @Test func anAudiobookServerAloneOpensBooksOnly() {
        #expect(AppEntry.screen(hasMusicServer: false, hasBookServer: true) == .booksOnly)
    }
}
