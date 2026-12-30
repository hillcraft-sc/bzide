import NavidromeCore
import SwiftUI

/// Apple Weather's credit: its " Weather" mark and a link to its legal page,
/// both of which Apple's terms ask for. One line, the size of body text.
struct AppleWeatherCredit: View {
    /// Apple's page about the credit and its data sources, for Settings, where
    /// WeatherKit hasn't been asked for anything (so nothing is sent).
    static let dataSourcesURL = URL(string: "https://developer.apple.com/weatherkit/data-source-attribution/")

    let legalPageURL: URL
    /// The mark as WeatherKit's image; without it, the same mark as text.
    var markURL: URL?
    @ScaledMetric(relativeTo: .body) private var markHeight = 15.0

    var body: some View {
        Link(destination: legalPageURL) {
            HStack(alignment: .center, spacing: 10) {
                if let markURL {
                    AsyncImage(url: markURL) { image in
                        image.resizable().scaledToFit()
                    } placeholder: {
                        textMark
                    }
                    .frame(height: markHeight)
                } else {
                    textMark
                }
                Text("Legal").underline().foregroundStyle(.tint)
            }
            .font(.body)
            // Full-size to tap, without taking up the room.
            .frame(minHeight: 44)
            .contentShape(.rect)
            .padding(.vertical, -12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Apple Weather, legal information and data sources")
    }

    /// U+F8FF is Apple's logo in Apple's fonts.
    private var textMark: some View {
        Text(verbatim: "\u{F8FF} Weather").fontWeight(.semibold)
    }
}

/// The credit as a row of the Weather (Live) settings, on both platforms.
/// Not shown with MET Norway as the source, whose weather isn't Apple's.
struct AppleWeatherSettingsRow: View {
    let source: LiveWeatherProvider

    var body: some View {
        if source == .apple, let url = AppleWeatherCredit.dataSourcesURL {
            LabeledContent("Weather Data") {
                AppleWeatherCredit(legalPageURL: url).foregroundStyle(.primary)
            }
        }
    }
}
