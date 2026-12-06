import SwiftUI

/// One row of the sidebar, drawn here rather than by the list: a macOS sidebar
/// colors its icons and selected row with the system accent whatever the app's
/// tint, so a theme's accent only shows if the row paints itself.
struct MacSidebarRow: View {
    let title: String
    let symbol: String
    var isSelected = false
    var isBusy = false
    let action: () -> Void
    @Environment(\.themeAccent) private var themeAccent

    private var accent: Color { themeAccent ?? .accentColor }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(isSelected ? Color.white : accent)
                    .frame(width: 22)
                Text(title).foregroundStyle(isSelected ? Color.white : Color.primary)
                Spacer(minLength: 0)
                if isBusy { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(.rect)
            .background(isSelected ? accent : Color.clear, in: .rect(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .listRowSeparator(.hidden)
        .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
