import AVKit
import SwiftUI

/// The system's audio output picker (AirPlay speakers and TVs, Bluetooth, this
/// device), drawn in the theme's accent like the buttons beside it.
struct AirPlayButton {
    @Environment(\.themeAccent) private var accent

    private func configure(_ picker: AVRoutePickerView) {
        #if os(macOS)
        picker.isRoutePickerButtonBordered = false
        #endif
    }
}

#if canImport(UIKit)
import UIKit

extension AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        // Audio only: list speakers before TVs.
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ picker: AVRoutePickerView, context: Context) {
        let color = accent.map(UIColor.init) ?? .tintColor
        picker.tintColor = color
        picker.activeTintColor = color
    }
}
#else
import AppKit

extension AirPlayButton: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        configure(picker)
        return picker
    }

    func updateNSView(_ picker: AVRoutePickerView, context: Context) {
        picker.player = nil
    }
}
#endif
