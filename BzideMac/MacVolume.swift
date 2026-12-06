import NavidromeCore
import SwiftUI

/// Bzide's own volume, on top of the Mac's: a speaker and a slider. One level
/// for music and audiobooks, remembered between launches.
struct MacVolumeSlider: View {
    let model: AppModel
    /// `nil` for the system colors; a color on the dark player screens.
    var ink: Color?
    @AppStorage("macVolume") private var volume = 1.0

    var body: some View {
        HStack(spacing: 6) {
            Button(volume == 0 ? "Unmute" : "Mute", systemImage: symbol) { volume = volume == 0 ? 1 : 0 }
                .labelStyle(.iconOnly).buttonStyle(.plain)
                .frame(width: 20)
                .help(volume == 0 ? "Unmute" : "Mute")
            Slider(value: $volume, in: 0...1)
                .controlSize(.mini)
                .frame(width: 80)
                .accessibilityLabel("Volume")
        }
        .foregroundStyle(ink ?? .secondary)
        .onChange(of: volume, initial: true) {
            model.library?.engine.userVolume = Float(volume)
            model.books.userVolume = Float(volume)
        }
    }

    private var symbol: String {
        switch volume {
        case 0: "speaker.slash.fill"
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }
}
