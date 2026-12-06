import NavidromeCore
import SwiftUI

/// Nothing connected: asks what to connect. A music server (with or without
/// audiobooks): the library. Only an audiobook server: the audiobook-only app.
struct ContentView: View {
    let model: AppModel

    var body: some View {
        Group {
            switch AppEntry.screen(hasMusicServer: model.library != nil, hasBookServer: model.audiobooks.isConnected) {
            case .music:
                if let library = model.library { RootView(model: model, library: library) }
            case .booksOnly:
                BookOnlyRootView(model: model)
            case .welcome:
                WelcomeView(model: model)
            }
        }
        #if DEBUG
        .task { await ScreenshotScript.signInIfNeeded(model) }
        #endif
        // The widgets draw in the app's theme.
        .onChange(of: model.appearance.settings, initial: true) { _, settings in
            WidgetBridge.shareTheme(settings)
        }
    }
}
