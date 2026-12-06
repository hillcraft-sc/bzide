import NavidromeCore
import SwiftUI

/// Settings > About: the version, and where the open source code and its
/// issues are. Shared by the full Settings and the audiobook-only one.
struct AboutSection: View {
    private static let sourceURL = URL(string: "https://github.com/hillcraft-sc/bzide")
    private static let issuesURL = URL(string: "https://github.com/hillcraft-sc/bzide/issues")

    /// "1.1 (3)", for bug reports.
    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// The version, and where the open source code and its issues are. The
    /// links open in the browser: Bzide itself sends nothing to GitHub.
    var body: some View {
        Section {
            LabeledContent("Version", value: versionText)
            if let url = Self.sourceURL {
                Link(destination: url) {
                    Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .accessibilityHint("Opens GitHub in your browser")
            }
            if let url = Self.issuesURL {
                Link(destination: url) {
                    Label("Report a Problem", systemImage: "exclamationmark.bubble")
                }
                .accessibilityHint("Opens GitHub in your browser")
            }
        } header: {
            Text("About")
        } footer: {
            Text("Bzide is free, open source software (GPL-3.0). Source Code and Report a Problem open GitHub in your browser; Bzide sends nothing to it. Reports there are public, so leave out anything private.")
        }
        .themedRows(grouped: true)
    }
}

/// Settings > Appearance: the theme and its accent. Shared by the full
/// Settings and the audiobook-only one.
struct AppearanceSection: View {
    @Bindable var appearance: AppearanceModel

    var body: some View {
        Section {
            Picker("Theme", selection: $appearance.settings.theme) {
                Section {
                    ForEach([AppTheme.system, .light, .dark], id: \.self) { Text($0.title).tag($0) }
                }
                ForEach(ThemeFamily.allCases, id: \.self) { family in
                    Section(family.title) {
                        ForEach(family.themes, id: \.self) { Text($0.title).tag($0) }
                    }
                }
            }
            if let palette = appearance.palette, let family = appearance.settings.theme.family,
               let current = appearance.settings.themeAccent {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Accent")
                        Spacer()
                        Text(current.title).foregroundStyle(.secondary)
                    }
                    SwatchGrid(
                        options: palette.accents,
                        color: { Color($0.color) },
                        title: \.title,
                        isSelected: { $0.id == current.id },
                        checkmark: Color(palette.base),
                        choose: { appearance.settings.setAccent($0.id, for: family) }
                    )
                }
                .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Accent")
                        Spacer()
                        Text(appearance.settings.systemAccent.title).foregroundStyle(.secondary)
                    }
                    SwatchGrid(
                        options: SystemAccent.allCases,
                        color: \.color,
                        title: \.title,
                        isSelected: { $0 == appearance.settings.systemAccent },
                        checkmark: .white,
                        choose: { appearance.settings.systemAccent = $0 }
                    )
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Appearance")
        } footer: {
            if let family = appearance.settings.theme.family {
                Text("Colors from \(family.title) (\(family.source)).")
            }
        }
        .themedRows(grouped: true)
    }
}
