import AVFoundation
import SwiftUI

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// Small differences between iPhone and Mac that the shared screens would
// otherwise each have to `#if` around. Each does the Mac thing where the
// iPhone's doesn't exist.

extension View {
    /// A small title in the bar (iPhone). A Mac window's title is always small.
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// The keyboard for typing a web address (iPhone); nothing on a Mac.
    func urlKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.URL)
        #else
        self
        #endif
    }

    /// No automatic capital letters (iPhone); a Mac doesn't add them.
    func noAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    /// Capitalizes each word (iPhone); a Mac doesn't add them.
    func wordsAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.words)
        #else
        self
        #endif
    }

    /// Full screen on iPhone; a sheet on Mac, which has no full-screen cover.
    func fullScreenCoverOrSheet<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented, content: content)
        #endif
    }
}

enum Clipboard {
    static func copy(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

extension Color {
    /// The row and page backgrounds a list draws by default: the iPhone's
    /// system colors, and the Mac's window and control colors.
    static func systemBackground(grouped: Bool) -> Color {
        #if canImport(UIKit)
        Color(uiColor: grouped ? .secondarySystemGroupedBackground : .systemBackground)
        #else
        Color(nsColor: grouped ? .controlBackgroundColor : .windowBackgroundColor)
        #endif
    }

    /// A color that differs in light and dark mode, built outside the main
    /// actor: SwiftUI also resolves colors on its render thread, and a
    /// main-actor closure called there stops the app (seen on device, 2026-10-26).
    nonisolated static func adaptive(light: (red: Double, green: Double, blue: Double), dark: (red: Double, green: Double, blue: Double)) -> Color {
        #if canImport(UIKit)
        Color(uiColor: UIColor { @Sendable traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
        })
        #else
        Color(nsColor: NSColor(name: nil) { @Sendable appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(red: c.red, green: c.green, blue: c.blue, alpha: 1)
        })
        #endif
    }
}

extension SearchFieldPlacement {
    /// A search field that stays in view: under the title on iPhone, in the
    /// toolbar on a Mac.
    static var pinnedSearchField: SearchFieldPlacement {
        #if os(iOS)
        .navigationBarDrawer(displayMode: .always)
        #else
        .automatic
        #endif
    }
}

enum AccessibilityAnnouncement {
    /// Has VoiceOver say `text` now.
    @MainActor
    static func post(_ text: String) {
        #if canImport(UIKit)
        UIAccessibility.post(notification: .announcement, argument: text)
        #else
        guard let element = NSApp.mainWindow ?? NSApp else { return }
        NSAccessibility.post(element: element, notification: .announcementRequested, userInfo: [.announcement: text])
        #endif
    }
}

/// Keeps the screen on (the visualizer), as `isIdleTimerDisabled` does on an iPhone.
@MainActor
enum ScreenWake {
    #if !canImport(UIKit)
    private static var activity: (any NSObjectProtocol)?
    #endif

    static func keepAwake(_ on: Bool) {
        #if canImport(UIKit)
        UIApplication.shared.isIdleTimerDisabled = on
        #else
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .idleDisplaySleepDisabled, reason: "Visualizer")
        } else if !on, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
        #endif
    }
}

extension View {
    /// Hides the iPhone's status bar; a Mac window has none.
    func hidingStatusBar() -> some View {
        #if os(iOS)
        statusBarHidden()
        #else
        self
        #endif
    }
}

/// Whether audio is going to an AirPlay speaker or TV: asked of the audio
/// session on iPhone. A Mac doesn't tell the app, so it says no.
enum AirPlayRoute {
    static var isActive: Bool {
        #if os(iOS)
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
        #else
        false
        #endif
    }

    /// Posted when the output changes (never, on a Mac).
    static var changed: NotificationCenter.Publisher {
        #if os(iOS)
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
        #else
        NotificationCenter.default.publisher(for: Notification.Name("BzideNoAirPlayRouteChange"))
        #endif
    }
}

extension Color {
    /// This color moved `amount` (0...1) of the way toward `other`.
    func mixed(with other: Color, amount: Double) -> Color {
        let environment = EnvironmentValues()
        let a = resolve(in: environment), b = other.resolve(in: environment)
        let t = Float(amount)
        return Color(
            .sRGB, red: Double(a.red + (b.red - a.red) * t), green: Double(a.green + (b.green - a.green) * t),
            blue: Double(a.blue + (b.blue - a.blue) * t), opacity: Double(a.opacity + (b.opacity - a.opacity) * t)
        )
    }

    /// Hue, saturation and brightness, each 0...1.
    var hsb: (hue: Double, saturation: Double, brightness: Double) {
        let c = resolve(in: EnvironmentValues())
        let r = Double(c.red), g = Double(c.green), b = Double(c.blue)
        let high = max(r, g, b), low = min(r, g, b), delta = high - low
        guard delta > 0 else { return (0, 0, high) }
        var hue: Double
        switch high {
        case r: hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
        case g: hue = (b - r) / delta + 2
        default: hue = (r - g) / delta + 4
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, delta / high, high)
    }
}

extension View {
    /// The mini player above the tab bar (iPhone); at the bottom of the window on a Mac.
    func miniPlayerAccessory<Content: View>(@ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        tabViewBottomAccessory(content: content)
        #else
        safeAreaInset(edge: .bottom, content: content)
        #endif
    }
}

extension View {
    /// A list that is always in reorder mode (iPhone's edit mode); a Mac
    /// list's rows drag without one.
    func alwaysReorderable() -> some View {
        #if os(iOS)
        environment(\.editMode, .constant(.active))
        #else
        self
        #endif
    }
}

extension View {
    /// The keyboard for typing an email address (iPhone); nothing on a Mac.
    func emailKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.emailAddress)
        #else
        self
        #endif
    }
}

extension View {
    /// On a Mac a bare button or menu gets a bordered, square look; for
    /// controls drawn over artwork the iPhone's plain look is wanted.
    func plainButtonsOnMac() -> some View {
        #if os(macOS)
        buttonStyle(.plain).menuStyle(.borderlessButton)
        #else
        self
        #endif
    }
}
