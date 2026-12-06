import SwiftUI

/// The Settings window (⌘,). Being rebuilt pane by pane; the account is first.
struct MacSettings: View {
    let model: AppModel

    var body: some View {
        TabView {
            Form {
                if let account = model.account {
                    LabeledContent("Server", value: account.server)
                    LabeledContent("User", value: account.username)
                }
                Button("Sign Out", role: .destructive) { model.signOut() }
                    .disabled(model.library == nil)
            }
            .formStyle(.grouped)
            .tabItem { Label("Account", systemImage: "person.crop.circle") }
        }
        .frame(width: 520, height: 320)
    }
}
