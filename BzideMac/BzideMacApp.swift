import NavidromeCore
import SwiftUI

/// The macOS app (Gitea #48). It shares `NavidromeCore` with the iPhone app and
/// has its own screens; see docs/MILESTONES.md for what's in so far.
@main
struct BzideMacApp: App {
    @State private var model = AppModel.shared

    var body: some Scene {
        WindowGroup("Bzide") {
            MacRootView(model: model)
                .appTheme(model.appearance)
                .frame(minWidth: 960, minHeight: 640)
        }
        .commands {
            PlaybackCommands(model: model)
        }
    }
}

/// The Playback menu, with the space bar and the usual shortcuts.
struct PlaybackCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandMenu("Playback") {
            // Space is handled by the library window (see `MacLibraryView`); a
            // menu shortcut without a modifier doesn't fire while a list has focus.
            Button("Play/Pause") { model.library?.engine.togglePlayPause() }
                .keyboardShortcut("p", modifiers: .command)
            Button("Next") { model.library?.engine.next() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Previous") { model.library?.engine.previous() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
        }
    }
}
