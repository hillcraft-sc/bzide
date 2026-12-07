#if DEBUG
import AppKit

/// For App Store screenshots (`scripts/mac-screenshots.sh`): the window at the
/// size the Mac App Store takes, 1440 x 900 points (2880 x 1800 pixels on a
/// Retina display), whatever size it opened at.
@MainActor
enum MacScreenshotWindow {
    static func fit() {
        guard ScreenshotScript.screen != nil else { return }
        Task {
            // The window exists a moment after the view appears.
            for _ in 0..<20 {
                if let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
                    window.setFrame(NSRect(x: 40, y: 60, width: 1440, height: 900), display: true)
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }
}
#endif
