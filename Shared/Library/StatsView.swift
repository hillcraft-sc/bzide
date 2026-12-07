import Charts
import NavidromeCore
import SwiftUI

/// Stats for Nerds (Gitea #54): the library and the listening in plain
/// numbers and charts. Everything is worked out on this iPhone
/// (`ListeningStats`); the view only draws it.
struct StatsView: View {
    let settings: StreamingSettingsModel
    let downloads: DownloadManager
    @State private var model: LoadModel<ListeningStats>
    @Environment(\.themeAccent) private var themeAccent

    init(makeModel: () -> LoadModel<ListeningStats>, settings: StreamingSettingsModel, downloads: DownloadManager) {
        _model = State(initialValue: makeModel())
        self.settings = settings
        self.downloads = downloads
    }

    var body: some View {
        List {
            switch model.state {
            case .loading:
                ProgressView().frame(maxWidth: .infinity)
            case .failed(let message):
                Text(message).foregroundStyle(.secondary)
                Button("Try Again") { Task { await model.load() } }
            case .loaded(let stats):
                content(stats)
            }
            sourceSection
        }
        .navigationTitle("Stats for Nerds")
        .inlineNavigationTitle()
        // Again when the server-counts choice changes.
        .task(id: settings.settings.statsIncludeServer) { await model.load() }
        .refreshable { await model.load() }
    }

    @ViewBuilder
    private func content(_ stats: ListeningStats) -> some View {
        Section("Library") {
            LabeledContent("Songs", value: stats.songCount.formatted())
            LabeledContent("Albums", value: stats.albumCount.formatted())
            LabeledContent("Artists", value: stats.artistCount.formatted())
            LabeledContent("Total Length", value: Self.length(stats.librarySeconds))
        }
        Section("Listening") {
            LabeledContent(stats.includesServer ? "Plays, All Time" : "Plays in History", value: stats.totalPlays.formatted())
            LabeledContent("Listened This Week", value: Self.length(stats.secondsThisWeek))
            LabeledContent("Listened in 30 Days", value: Self.length(stats.secondsThisMonth))
            if let hour = stats.busiestHour {
                LabeledContent("Busiest Time of Day", value: Self.hourName(hour))
            }
        }
        Section("Plays per Day, Last 30 Days") {
            Chart(stats.playsPerDay) { day in
                BarMark(x: .value("Day", day.day, unit: .day), y: .value("Plays", day.plays))
                    .foregroundStyle(themeAccent ?? Color.accentColor)
            }
            .frame(height: 160)
            .accessibilityLabel("Plays per day, last 30 days")
            .accessibilityValue("\(stats.playsPerDay.map(\.plays).reduce(0, +)) plays")
        }
        Section("Plays by Time of Day") {
            Chart(Array(stats.playsPerHour.enumerated()), id: \.offset) { hour, plays in
                // Hours are plain numbers with no unit, so the bar width is set here.
                BarMark(x: .value("Hour", hour), y: .value("Plays", plays), width: .ratio(0.8))
                    .foregroundStyle(themeAccent ?? Color.accentColor)
            }
            .chartXScale(domain: -0.5...23.5)
            .chartXAxis { AxisMarks(values: [0, 6, 12, 18]) { value in
                AxisGridLine()
                AxisValueLabel { if let hour = value.as(Int.self) { Text(Self.hourName(hour)) } }
            } }
            .frame(height: 140)
            .accessibilityLabel("Plays by time of day")
            .accessibilityValue(stats.busiestHour.map { "Busiest at \(Self.hourName($0))" } ?? "No plays yet")
        }
        ranking("Top Artists", stats.topArtists)
        ranking("Top Albums", stats.topAlbums)
    }

    /// A ranking as a bar chart with each count written on its bar.
    @ViewBuilder
    private func ranking(_ title: String, _ items: [RankedPlays]) -> some View {
        Section(title) {
            if items.isEmpty {
                Text("Nothing played yet").foregroundStyle(.secondary)
            } else {
                RankedBars(items: items)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(title)
            }
        }
    }

    private var sourceSection: some View {
        @Bindable var settings = settings
        return Section {
            Toggle("Include Server Play Counts", isOn: $settings.settings.statsIncludeServer)
            LabeledContent("Downloads on This iPhone", value: downloads.totalBytes.formatted(.byteCount(style: .file)))
        } header: {
            Text("Bzide")
        } footer: {
            Text("Plays, the charts and the time listened come from History on this iPhone, which keeps plays for the time set by Keep History For in Settings. Include Server Play Counts makes the play total and the Top lists use your server's counts instead, which cover every app and all time. The charts by day and time of day always come from this iPhone, since the server doesn't keep when. Everything is worked out on this iPhone; nothing is sent anywhere.")
        }
    }

    private static func length(_ seconds: Int) -> String {
        guard seconds >= 60 else { return Duration.seconds(seconds).formatted(.units(allowed: [.seconds], width: .abbreviated)) }
        let allowed: Set<Duration.UnitsFormatStyle.Unit> = seconds >= 86_400 ? [.days, .hours] : [.hours, .minutes]
        return Duration.seconds(seconds).formatted(.units(allowed: allowed, width: .abbreviated, maximumUnitCount: 2))
    }

    private static func hourName(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return date.formatted(.dateTime.hour())
    }
}

/// A ranking as rows: the name above, its count at the end, and a bar under
/// them sized to the top one. (A chart's own axis labels sat on top of its
/// bars and gridlines.)
struct RankedBars: View {
    let items: [RankedPlays]
    @Environment(\.themeAccent) private var themeAccent

    var body: some View {
        let most = max(items.map(\.plays).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.name).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(item.plays.formatted()).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                    }
                    GeometryReader { geometry in
                        Capsule()
                            .fill(themeAccent ?? Color.accentColor)
                            .frame(width: max(geometry.size.width * CGFloat(item.plays) / CGFloat(most), 4))
                    }
                    .frame(height: 8)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(item.name), \(item.plays) plays")
            }
        }
    }
}
