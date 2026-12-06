import NavidromeCore
import SwiftUI
import WidgetKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Connects `WidgetFeed` to the app's artwork and to WidgetKit: the Now
/// Playing and Shortcuts widgets and the Favorite Song control read what it writes.
@MainActor
enum WidgetBridge {
    /// Big enough for the medium widget's cover on any iPhone, small enough
    /// for WidgetKit's image limits.
    static let artworkPixels = 400

    /// One feed for the app: music while it holds the player, a book while one does.
    static func makeFeed(model: AppModel) -> WidgetFeed {
        let feed = WidgetFeed(
            music: { [weak model] in model?.library.map { ($0.engine, $0.stars) } },
            books: model.books,
            isBookActive: { [weak model] in model?.activePlayback?.source == .book },
            store: .shared(),
            artwork: { [weak model] cover in
                guard let image = await model?.widgetCover(cover, pixels: artworkPixels) else { return nil }
                return jpeg(image)
            },
            reload: reload
        )
        observeTermination(of: feed)
        return feed
    }

    /// Posted on the main thread; the handler is built nonisolated, as
    /// NotificationCenter's closures aren't main-actor isolated.
    nonisolated private static func observeTermination(of feed: WidgetFeed) {
        NotificationCenter.default.addObserver(forName: terminateNotification, object: nil, queue: .main) { [weak feed] _ in
            MainActor.assumeIsolated { feed?.appWillTerminate() }
        }
    }

    nonisolated private static var terminateNotification: Notification.Name {
        #if canImport(UIKit)
        UIApplication.willTerminateNotification
        #else
        NSApplication.willTerminateNotification
        #endif
    }

    /// After signing out: the widgets show nothing playing, not the last account's song.
    static func clear() {
        let store = WidgetSnapshotStore.shared()
        store.write(nil)
        store.writeArtwork(nil)
        reload()
    }

    /// Shares the theme's colors with the widgets (and redraws them) when
    /// they've changed. A system accent is resolved for light and dark mode,
    /// as the widgets follow the phone's mode with it.
    static func shareTheme(_ settings: AppearanceSettings) {
        let theme: WidgetTheme
        if let palette = settings.theme.palette, let accent = settings.themeAccent {
            theme = WidgetTheme(palette: palette, accent: accent.color)
        } else {
            let color = settings.systemAccent.color
            theme = WidgetTheme(colors: nil, accentLight: hex(color, style: .light), accentDark: hex(color, style: .dark))
        }
        let store = WidgetSnapshotStore.shared()
        guard store.readTheme() != theme else { return }
        store.writeTheme(theme)
        reload()
    }

    private static func hex(_ color: Color, style: ColorScheme) -> UInt32 {
        var environment = EnvironmentValues()
        environment.colorScheme = style
        let resolved = color.resolve(in: environment)
        func byte(_ value: Float) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        return byte(resolved.red) << 16 | byte(resolved.green) << 8 | byte(resolved.blue)
    }

    private static func reload() {
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.nowPlaying)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.shortcuts)
        ControlCenter.shared.reloadControls(ofKind: WidgetKinds.favoriteControl)
    }

    /// Scaled down if the server sent it bigger than asked.
    private static func jpeg(_ image: PlatformImage) -> Data? {
        image.encoded(.jpeg(quality: 0.8), longestSide: artworkPixels)
    }
}
