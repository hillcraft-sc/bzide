import SwiftUI

/// Connecting to a Navidrome server, in a plain Mac form.
struct MacSignIn: View {
    let model: AppModel
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var apiKey = ""
    @State private var usesAPIKey = false
    @State private var isConnecting = false
    @State private var isConnectingBooks = false

    private var canConnect: Bool {
        !server.isEmpty && (usesAPIKey ? !apiKey.isEmpty : !username.isEmpty && !password.isEmpty)
    }

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "music.note.house.fill").font(.system(size: 56)).foregroundStyle(.tint)
            Text("Connect to Navidrome").font(.largeTitle.bold())
            Form {
                TextField("Server", text: $server, prompt: Text("https://music.example.com"))
                    .multilineTextAlignment(.leading)
                Picker("Sign in with", selection: $usesAPIKey) {
                    Text("Password").tag(false)
                    Text("API Key").tag(true)
                }
                .pickerStyle(.segmented)
                if usesAPIKey {
                    SecureField("API Key", text: $apiKey)
                        .multilineTextAlignment(.leading)
                } else {
                    TextField("Username", text: $username)
                        .multilineTextAlignment(.leading)
                    SecureField("Password", text: $password)
                        .multilineTextAlignment(.leading)
                }
            }
            .formStyle(.grouped)
            .frame(width: 420, height: usesAPIKey ? 190 : 230)
            if let error = model.signInError {
                Text(error).foregroundStyle(.red).frame(width: 420)
            }
            HStack {
                Button("Use Audiobookshelf Instead…") { isConnectingBooks = true }
                Button("Try the Demo Server") { Task { await model.signInToDemo() } }
                Button("Connect") {
                    isConnecting = true
                    Task {
                        await model.signIn(serverURL: server, username: username, password: password, apiKey: usesAPIKey ? apiKey : nil)
                        isConnecting = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!canConnect || isConnecting)
            }
            if isConnecting { ProgressView().controlSize(.small) }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $isConnectingBooks) {
            VStack(spacing: 0) {
                AudiobooksPane(model: model).frame(width: 520, height: 460)
                Divider()
                HStack { Spacer(); Button("Done") { isConnectingBooks = false }.keyboardShortcut(.defaultAction) }.padding(12)
            }
        }
    }
}
