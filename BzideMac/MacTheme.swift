import NavidromeCore
import SwiftUI

// The Mac app's themes are the iPhone's (`appTheme`: light or dark, the accent,
// `themePalette`). A theme's colors reach the Mac in three places: the window
// behind everything, the sidebar, and the bars. Lists and tables are made
// transparent so the window's color shows through. The System, Light and
// Dark themes have no palette and keep the Mac's own materials.

extension View {
    /// Applied once at the root of a window: the theme (see `appTheme`), the
    /// window's background, and transparent lists, tables and forms.
    func macTheme(_ appearance: AppearanceModel) -> some View {
        appTheme(appearance).modifier(MacThemeRoot())
    }

    /// The theme's main background behind a window's content: the window's own
    /// background doesn't always show through the detail column.
    func macThemedContent() -> some View {
        modifier(MacThemedContent())
    }

    /// The theme's color behind a sidebar or bar; the Mac's material without one.
    func macThemedBar(sidebar: Bool = false) -> some View {
        modifier(MacThemedBar(sidebar: sidebar))
    }
}

private struct MacThemeRoot: ViewModifier {
    @Environment(\.themePalette) private var palette

    // Always the same modifiers, with nil or default values for the system
    // themes: an `if` would rebuild the window when the theme changes.
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(palette == nil ? .automatic : .hidden)
            .containerBackground(palette.map { Color($0.base) } ?? Color(nsColor: .windowBackgroundColor), for: .window)
    }
}

private struct MacThemedContent: ViewModifier {
    @Environment(\.themePalette) private var palette

    // A grouped form keeps its own opaque background unless it's turned off
    // on the form itself (set from far above, it didn't take in Settings).
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(palette == nil ? .automatic : .hidden)
            .background {
                if let palette { Color(palette.base).ignoresSafeArea() }
            }
    }
}

private struct MacThemedBar: ViewModifier {
    let sidebar: Bool
    @Environment(\.themePalette) private var palette
    @Environment(\.themeAccent) private var accent

    // The sidebar's color runs under the toolbar and the bar too (the system
    // sidebar is translucent over whatever is behind it); a sidebar without a
    // theme keeps the system's material.
    func body(content: Content) -> some View {
        content
            // The sidebar takes the system accent for its icons and selection
            // unless told otherwise; a list's own tint is what it follows.
            .tint(accent)
            .listItemTint(sidebar ? accent.map { ListItemTint.fixed($0) } : nil)
            .background {
                if let palette {
                    Color(palette.mantle).ignoresSafeArea()
                } else if !sidebar {
                    Rectangle().fill(.bar)
                }
            }
    }
}
