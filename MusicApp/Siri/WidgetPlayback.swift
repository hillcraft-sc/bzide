import NavidromeCore

/// The app's side of the widgets' buttons (PlaybackIntentDefinitions.swift):
/// the same as the lock screen's and the Home Screen quick actions'.
@MainActor
enum WidgetPlayback {
    static func perform(_ command: WidgetCommand) async {
        let model = AppModel.shared
        // A book holding the player: the buttons are the book's.
        if model.activePlayback?.source == .book, model.books.book != nil {
            switch command {
            case .togglePlayPause: model.books.togglePlayPause(); return
            case .resume: model.books.play(); return
            case .skipBack: model.books.skipBack(); return
            case .skipForward: model.books.skipForward(); return
            case .next: model.books.nextChapter(); return
            case .previous: model.books.previousChapter(); return
            // A music mix starts music, which takes the player from the book.
            case .randomMix, .myCuts: break
            }
        }
        guard let library = model.library else { return }
        let engine = library.engine
        switch command {
        case .skipBack, .skipForward: break
        case .togglePlayPause: engine.togglePlayPause()
        case .next: engine.next()
        case .previous: engine.previous()
        case .resume: engine.play()
        // Awaited, so the system keeps the app running until the music starts.
        case .randomMix: await library.randomMix.start()
        case .myCuts: await library.spinOff.startRated()
        }
    }
}
