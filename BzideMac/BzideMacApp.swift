import NavidromeCore
import SwiftUI

/// The macOS app (Gitea #48): the iPhone app's features in a Mac window, from
/// the code in `Shared/`. This file and `MacShell.swift` are the Mac's own.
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

        // Settings (⌘,), the same screen as the iPhone's, in a window of its own.
        Settings {
            MacSettingsWindow(model: model)
                .appTheme(model.appearance)
                .frame(minWidth: 560, minHeight: 640)
        }
    }
}

struct MacSettingsWindow: View {
    let model: AppModel

    var body: some View {
        NavigationStack {
            if let library = model.library {
                FullSettingsView(model: model, library: library)
            } else if model.audiobooks.isConnected {
                BookOnlySettingsView(model: model)
            } else {
                ContentUnavailableView("Not Connected", systemImage: "gear", description: Text("Connect a server in the main window first."))
            }
        }
    }
}

/// The Playback menu, with the usual shortcuts. The space bar is handled by
/// the window itself (see `MacMusicShell`).
struct PlaybackCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandMenu("Playback") {
            Button("Play/Pause") { model.library?.engine.togglePlayPause() }
                .keyboardShortcut("p", modifiers: .command)
            Button("Next") { model.library?.engine.next() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Previous") { model.library?.engine.previous() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Divider()
            Button("Search") { NotificationCenter.default.post(name: .bzideFocusSearch, object: nil) }
                .keyboardShortcut("f", modifiers: .command)
        }
    }
}
