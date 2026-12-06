import NavidromeCore
import SwiftUI

/// Settings > CarPlay > Tab Order: which tabs a car shows first. A car shows
/// only as many as it allows, from the top; Audiobooks only appears once an
/// Audiobookshelf server is connected.
struct CarPlayTabOrderView: View {
    @Bindable var settings: StreamingSettingsModel

    private var order: [CarPlayTab] { CarPlayTab.arranged(settings.settings.carPlayTabOrder) }

    var body: some View {
        List {
            Section {
                ForEach(order) { tab in
                    Text(tab.title)
                }
                .onMove { from, to in
                    var moved = order
                    moved.move(fromOffsets: from, toOffset: to)
                    settings.settings.carPlayTabOrder = moved
                }
            } footer: {
                Text("Drag to change the order. A car shows only as many tabs as it has room for, starting from the top, so put the ones you use most first. Audiobooks only appears once an Audiobookshelf server is connected.")
            }
            .themedRows(grouped: true)
            Section {
                Button("Reset Order") { settings.settings.carPlayTabOrder = CarPlayTab.defaultOrder }
                    .disabled(order == CarPlayTab.defaultOrder)
            }
            .themedRows(grouped: true)
        }
        .themedList(grouped: true)
        .readableWidth()
        .navigationTitle("Tab Order")
        .navigationBarTitleDisplayMode(.inline)
        // Always in reorder mode: it's the only thing this list does.
        .environment(\.editMode, .constant(.active))
    }
}
