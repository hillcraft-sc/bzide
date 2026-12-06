import NavidromeCore
import SwiftUI

/// The macOS app (Gitea #48). It shares `NavidromeCore` with the iPhone app and
/// has its own screens; see docs/MILESTONES.md for what's in so far.
@main
struct BzideMacApp: App {
    @State private var model = MacModel()

    var body: some Scene {
        WindowGroup("Bzide") {
            MacRootView(model: model)
                .frame(minWidth: 720, minHeight: 480)
        }
        .commands {
            PlaybackCommands(model: model)
        }
    }
}

/// The Playback menu, with the space bar and the usual shortcuts.
struct PlaybackCommands: Commands {
    let model: MacModel

    var body: some Commands {
        CommandMenu("Playback") {
            Button("Play/Pause") { model.engine?.togglePlayPause() }
                .keyboardShortcut(.space, modifiers: [])
            Button("Next") { model.engine?.next() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Previous") { model.engine?.previous() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
        }
    }
}
