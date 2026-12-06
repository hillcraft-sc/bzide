import NavidromeCore
import SwiftUI
import UniformTypeIdentifiers

/// The backup as a file for the save panel.
private struct MacBackupFile: Transferable {
    let data: Data
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }
            .suggestedFileName { $0.name }
    }
}

/// Settings > Data: back up and restore, the numbers about your library and
/// listening, and the version.
struct MacDataPane: View {
    let model: AppModel
    let library: Library
    @State private var includesHistory = true
    @State private var exporting: MacBackupFile?
    @State private var isImporting = false
    @State private var restoring: AccountBackup?
    @State private var message: String?
    @State private var isShowingStats = false

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        Form {
            Section {
                Toggle("Include Play History", isOn: $includesHistory)
                Button("Back Up Bzide Data…", systemImage: "square.and.arrow.up", action: backUp)
                Button("Restore from Backup…", systemImage: "arrow.counterclockwise") { isImporting = true }
            } header: {
                Text("Backup")
            } footer: {
                Text("Saves your settings, Wishlist, saved stations and, if you like, play history in one file, wherever you choose. Bzide sends it nowhere. The file isn't encrypted. Never in it: your login, your server's address, downloads or the queue.")
            }
            Section {
                Button("Stats for Nerds…", systemImage: "chart.bar.xaxis") { isShowingStats = true }
            } footer: {
                Text("Your library and your listening in numbers and charts, worked out on this Mac.")
            }
            Section("About") {
                LabeledContent("Version", value: versionText)
                if let source = URL(string: "https://github.com/hillcraft-sc/bzide") {
                    Link("Source Code", destination: source)
                }
                if let issues = URL(string: "https://github.com/hillcraft-sc/bzide/issues") {
                    Link("Report a Problem", destination: issues)
                }
            }
        }
        .formStyle(.grouped)
        .fileExporter(
            isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
            item: exporting, contentTypes: [.json], defaultFilename: exporting?.name
        ) { result in
            if case .failure(let error) = result { message = "Couldn't save the backup: \(error.localizedDescription)" }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error): message = "Couldn't open the file: \(error.localizedDescription)"
            }
        }
        .confirmationDialog(
            "Restore this backup?",
            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
            presenting: restoring
        ) { backup in
            Button("Restore", role: .destructive) { restore(backup) }
        } message: { backup in
            Text(confirmation(backup))
        }
        .alert("Backup", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: {
            Text(message ?? "")
        }
        .sheet(isPresented: $isShowingStats) {
            VStack(spacing: 0) {
                StatsView(makeModel: { library.statsModel() }, settings: library.settings, downloads: library.downloads)
                Divider()
                HStack { Spacer(); Button("Done") { isShowingStats = false }.keyboardShortcut(.defaultAction) }.padding(12)
            }
            .frame(width: 560, height: 640)
        }
    }

    private func backUp() {
        do {
            let backup = try model.makeBackup(includingHistory: includesHistory)
            exporting = MacBackupFile(data: try backup.encoded(), name: backup.suggestedFileName)
        } catch {
            message = error.message
        }
    }

    private func read(_ url: URL) {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        do {
            restoring = try AccountBackup.decode(try Data(contentsOf: url))
        } catch let error as BackupError {
            message = error.message
        } catch {
            message = "Couldn't read the file: \(error.localizedDescription)"
        }
    }

    private func restore(_ backup: AccountBackup) {
        do {
            try model.restore(backup)
            message = "Restored the backup from \(backup.created.formatted(date: .abbreviated, time: .shortened))."
        } catch {
            message = error.message
        }
    }

    private func confirmation(_ backup: AccountBackup) -> String {
        let what = backup.hasHistory
            ? "your settings, Wishlist, saved stations and play history"
            : "your settings, Wishlist and saved stations (play history stays as it is)"
        var text = "From \(backup.created.formatted(date: .abbreviated, time: .shortened)). On this Mac, \(what) are replaced with the backup's."
        if model.isFromAnotherAccount(backup) { text += " It's from a different server or user." }
        return text
    }
}
