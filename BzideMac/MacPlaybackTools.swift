import AVKit
import NavidromeCore
import SwiftUI

/// The sleep timer: stop times to choose from, with the time left once one runs.
struct MacSleepTimerMenu: View {
    let timer: SleepTimer
    let isLive: Bool

    var body: some View {
        Menu {
            if timer.mode != nil {
                Button("Turn Off Timer", systemImage: "moon.slash") { timer.cancel() }
                Divider()
            }
            ForEach(SleepTimer.minuteChoices, id: \.self) { minutes in
                Button(minutes == 60 ? "1 Hour" : "\(minutes) Minutes") { timer.start(minutes: minutes) }
            }
            if !isLive {
                Button("End of Song") { timer.startEndOfSong() }
            }
        } label: {
            if timer.mode == nil {
                Label("Sleep Timer", systemImage: "moon.zzz").labelStyle(.iconOnly)
            } else {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack(spacing: 4) {
                        Image(systemName: "moon.zzz.fill")
                        Text(timer.stopsIn(at: context.date).map(Self.countdown) ?? "End").monospacedDigit()
                    }
                    .foregroundStyle(.tint)
                }
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sleep Timer")
    }

    private static func countdown(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// The ten-band equalizer in a popover: on or off, a preset, and a slider a band.
struct MacEqualizerPanel: View {
    @Bindable var equalizer: EqualizerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Toggle("Equalizer", isOn: $equalizer.settings.isOn).toggleStyle(.switch)
                Spacer()
                Picker("Preset", selection: $equalizer.settings.preset) {
                    ForEach(EqualizerPreset.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .frame(width: 160)
                .disabled(!equalizer.settings.isOn)
            }
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(EqualizerBands.frequencies.indices, id: \.self) { band in
                    VStack {
                        Slider(value: Binding(get: { equalizer.settings.gains[band] }, set: { equalizer.setGain($0, band: band) }),
                               in: EqualizerBands.range)
                            .frame(width: 120)
                            .rotationEffect(.degrees(-90))
                            .frame(width: 24, height: 120)
                        Text(EqualizerBands.label(EqualizerBands.frequencies[band])).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(!equalizer.settings.isOn)
            if equalizer.settings.preset == .custom {
                Button("Reset to Flat", role: .destructive) { equalizer.resetCustom() }
            }
            Text("Applies to songs played on this Mac. Radio stations and AirPlay can't be equalized: their audio doesn't pass through the app.")
                .font(.caption).foregroundStyle(.secondary).frame(width: 380, alignment: .leading)
        }
        .padding(18)
    }
}

/// The system's AirPlay and output picker.
struct MacAirPlayPicker: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.isRoutePickerButtonBordered = false
        return picker
    }

    func updateNSView(_ view: AVRoutePickerView, context: Context) {}
}
