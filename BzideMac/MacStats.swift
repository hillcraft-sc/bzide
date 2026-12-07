import Charts
import NavidromeCore
import SwiftUI

/// Stats for Nerds on the Mac: a dashboard of numbers and charts, worked out
/// on this Mac (`ListeningStats`, the same as the iPhone's); the view only draws it.
struct MacStats: View {
    let settings: StreamingSettingsModel
    let downloads: DownloadManager
    let close: () -> Void
    @State private var model: LoadModel<ListeningStats>
    @Environment(\.themeAccent) private var themeAccent
    @Environment(\.themePalette) private var palette

    init(makeModel: () -> LoadModel<ListeningStats>, settings: StreamingSettingsModel, downloads: DownloadManager, close: @escaping () -> Void) {
        _model = State(initialValue: makeModel())
        self.settings = settings
        self.downloads = downloads
        self.close = close
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Stats for Nerds").font(.title2.bold())
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.load() } }
                    .labelStyle(.iconOnly).buttonStyle(.plain).help("Refresh")
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            }
            .padding(16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch model.state {
                    case .loading:
                        ProgressView().frame(maxWidth: .infinity, minHeight: 240)
                    case .failed(let message):
                        ContentUnavailableView {
                            Label("Couldn't Load Stats", systemImage: "exclamationmark.triangle")
                        } description: {
                            Text(message)
                        } actions: {
                            Button("Try Again") { Task { await model.load() } }
                        }
                    case .loaded(let stats):
                        content(stats)
                    }
                    sourceCard
                }
                .padding(20)
            }
        }
        .frame(width: 900, height: 700)
        .macThemedContent()
        // Again when the server-counts choice changes.
        .task(id: settings.settings.statsIncludeServer) { await model.load() }
    }

    @ViewBuilder
    private func content(_ stats: ListeningStats) -> some View {
        heading("Library")
        HStack(spacing: 12) {
            tile("Songs", stats.songCount.formatted())
            tile("Albums", stats.albumCount.formatted())
            tile("Artists", stats.artistCount.formatted())
            tile("Total Length", Self.length(stats.librarySeconds))
        }
        heading("Listening")
        HStack(spacing: 12) {
            tile(stats.includesServer ? "Plays, All Time" : "Plays in History", stats.totalPlays.formatted())
            tile("Listened This Week", Self.length(stats.secondsThisWeek))
            tile("Listened in 30 Days", Self.length(stats.secondsThisMonth))
            tile("Busiest Time of Day", stats.busiestHour.map(Self.hourName) ?? "None Yet")
        }
        HStack(alignment: .top, spacing: 12) {
            card("Plays per Day, Last 30 Days") {
                Chart(stats.playsPerDay) { day in
                    BarMark(x: .value("Day", day.day, unit: .day), y: .value("Plays", day.plays))
                        .foregroundStyle(themeAccent ?? Color.accentColor)
                }
                .frame(height: 170)
                .accessibilityLabel("Plays per day, last 30 days")
                .accessibilityValue("\(stats.playsPerDay.map(\.plays).reduce(0, +)) plays")
            }
            card("Plays by Time of Day") {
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
                .frame(height: 170)
                .accessibilityLabel("Plays by time of day")
                .accessibilityValue(stats.busiestHour.map { "Busiest at \(Self.hourName($0))" } ?? "No plays yet")
            }
        }
        HStack(alignment: .top, spacing: 12) {
            ranking("Top Artists", stats.topArtists)
            ranking("Top Albums", stats.topAlbums)
        }
    }

    /// A theme's row color, else the Mac's.
    private var tileFill: AnyShapeStyle {
        palette.map { AnyShapeStyle(Color($0.surface0)) } ?? AnyShapeStyle(.quaternary.opacity(0.5))
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.headline).foregroundStyle(.secondary)
    }

    private func tile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(.title, design: .rounded, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(tileFill, in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(tileFill, in: .rect(cornerRadius: 10))
    }

    /// A ranking as a bar chart with each count written on its bar.
    private func ranking(_ title: String, _ items: [RankedPlays]) -> some View {
        card(title) {
            if items.isEmpty {
                Text("Nothing played yet").foregroundStyle(.secondary).frame(height: 60)
            } else {
                RankedBars(items: items)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(title)
            }
        }
    }

    private var sourceCard: some View {
        @Bindable var settings = settings
        return card("Bzide") {
            Toggle("Include Server Play Counts", isOn: $settings.settings.statsIncludeServer)
            LabeledContent("Downloads on This Mac", value: downloads.totalBytes.formatted(.byteCount(style: .file)))
            Text("Plays, the charts and the time listened come from History on this Mac, which keeps plays for the time set by Keep History For in Settings. Include Server Play Counts makes the play total and the Top lists use your server's counts instead, which cover every app and all time. The charts by day and time of day always come from this Mac, since the server doesn't keep when. Everything is worked out on this Mac; nothing is sent anywhere.")
                .font(.callout).foregroundStyle(.secondary)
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
