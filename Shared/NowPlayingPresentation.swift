import SwiftUI

extension View {
    /// Now Playing: a sheet in a compact window (every iPhone: swipe down to
    /// close), full screen in a window regular both ways (iPad, Gitea #22),
    /// where a sheet would be a card in the middle; there it closes with its
    /// chevron. By the space, not the device, as all layouts here. Full screen
    /// and wider than tall, it shows the queue beside the controls.
    func nowPlaying(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        modifier(NowPlayingPresentation(isPresented: isPresented, screen: content))
    }
}

private struct NowPlayingPresentation<Screen: View>: ViewModifier {
    @Binding var isPresented: Bool
    let screen: () -> Screen
    @Environment(\.horizontalSizeClass) private var horizontal
    @Environment(\.verticalSizeClass) private var vertical

    func body(content: Content) -> some View {
        if horizontal == .regular && vertical == .regular {
            content.fullScreenCoverOrSheet(isPresented: $isPresented, content: screen)
        } else {
            content.sheet(isPresented: $isPresented, content: screen)
        }
    }
}
