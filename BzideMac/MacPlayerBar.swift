import NavidromeCore
import SwiftUI

/// The bar along the bottom of the window: what's playing, the transport
/// buttons and a position slider. Clicking the cover or title goes to Now Playing.
struct MacPlayerBar: View {
    let library: Library
    let open: () -> Void

    private var engine: PlaybackEngine { library.engine }

    var body: some View {
        HStack(spacing: 16) {
            Button(action: open) {
                HStack(spacing: 12) {
                    ArtworkView(library: library, coverArtID: engine.currentCoverArtID, side: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(engine.currentTitle ?? "Not Playing")
                            .font(.headline)
                            .lineLimit(1)
                            .foregroundStyle(engine.queue.isEmpty ? .secondary : .primary)
                        if let artist = engine.queue.current?.song.artist {
                            Text(artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .frame(width: 260)
            .disabled(engine.queue.isEmpty)
            .accessibilityHint("Opens Now Playing")

            HStack(spacing: 14) {
                Button("Previous", systemImage: "backward.fill") { engine.previous() }
                Button(engine.status.isActive ? "Pause" : "Play", systemImage: engine.status.isActive ? "pause.fill" : "play.fill") {
                    engine.togglePlayPause()
                }
                .font(.title)
                Button("Next", systemImage: "forward.fill") { engine.next() }
                    .disabled(!engine.canGoNext)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .font(.title2)
            .disabled(engine.queue.isEmpty)

            if let duration = engine.duration, duration > 0, !engine.isLive {
                Text(time(engine.position)).monospacedDigit().foregroundStyle(.secondary)
                Slider(value: Binding(get: { min(engine.position, duration) }, set: { engine.seek(to: $0) }), in: 0...duration)
                    .accessibilityLabel("Position")
                Text(time(duration)).monospacedDigit().foregroundStyle(.secondary)
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private func time(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}

/// The same bar for an audiobook.
struct MacBookPlayerBar: View {
    let engine: AudiobookEngine
    let client: AudiobookshelfClient?
    let open: () -> Void

    var body: some View {
        BookMiniPlayer(engine: engine, client: client, open: open)
            .padding(.vertical, 12)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
    }
}
