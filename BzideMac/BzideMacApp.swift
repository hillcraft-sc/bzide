import NavidromeCore
import SwiftUI

/// Bzide for the Mac (Gitea #48). A Mac app of its own, in the Mac's own
/// look: system colors and controls, the user's accent color. It shares the
/// iPhone app's playback, library and account logic, none of its screens.
@main
struct BzideMacApp: App {
    @State private var model = AppModel.shared

    var body: some Scene {
        WindowGroup("Bzide", id: "main") {
            MacRoot(model: model)
                .macTheme(model.appearance)
                .frame(minWidth: 980, minHeight: 620)
        }
        .commands { MacCommands(model: model) }

        // Always-on-top little player, from the Window menu.
        Window("Mini Player", id: "mini") {
            MacMiniPlayer(model: model)
                .macTheme(model.appearance)
        }
        .windowResizability(.contentSize)
        .windowLevel(.floating)

        Settings {
            MacSettings(model: model)
                .macTheme(model.appearance)
        }
    }
}

struct MacRoot: View {
    let model: AppModel

    var body: some View {
        screen
        #if DEBUG
        // Screenshots: signs in to the demo server from the environment.
        .task {
            MacScreenshotWindow.fit()
            await ScreenshotScript.signInIfNeeded(model)
        }
        #endif
    }

    @ViewBuilder private var screen: some View {
        switch AppEntry.screen(hasMusicServer: model.library != nil, hasBookServer: model.audiobooks.isConnected) {
        case .music:
            if let library = model.library { MacMainWindow(model: model, library: library) }
        case .booksOnly:
            MacBooksOnlyWindow(model: model)
        case .welcome:
            MacSignIn(model: model)
        }
    }
}

struct MacCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandMenu("Controls") {
            Button("Play/Pause") { model.library?.engine.togglePlayPause() }
                .keyboardShortcut("p", modifiers: .command)
            Button("Next") { model.library?.engine.next() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Previous") { model.library?.engine.previous() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Divider()
            Button("Go to Search") { NotificationCenter.default.post(name: .bzideFocusSearch, object: nil) }
                .keyboardShortcut("f", modifiers: .command)
        }
    }
}

extension Notification.Name {
    static let bzideFocusSearch = Notification.Name("BzideFocusSearch")
}
