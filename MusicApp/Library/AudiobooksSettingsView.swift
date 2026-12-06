import AuthenticationServices
import NavidromeCore
import SwiftUI

/// Settings > Audiobooks: connect Bzide to an Audiobookshelf server. Nothing
/// of it shows elsewhere in the app until a server is connected.
struct AudiobooksSettingsView: View {
    let connection: AudiobookshelfConnection
    let engine: AudiobookEngine
    @State private var address = ""
    @State private var server: (url: URL, info: AudiobookshelfServerInfo)?
    @State private var method = Method.password
    @State private var username = ""
    @State private var password = ""
    @State private var apiKey = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var isConfirmingDisconnect = false
    @State private var webSignIn = WebSignIn()

    private enum Method: Hashable {
        case password, apiKey
    }

    var body: some View {
        Form {
            Group {
                if let credentials = connection.credentials {
                    connectedSections(credentials)
                } else {
                    connectSections
                }
            }
            .themedRows(grouped: true)
        }
        .themedList(grouped: true)
        .readableWidth()
        .navigationTitle("Audiobooks")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Disconnect Audiobookshelf?", isPresented: $isConfirmingDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { connection.disconnect() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Bzide forgets this login and removes books downloaded to this iPhone. Your books and places stay on the server.")
        }
    }

    // MARK: - Not connected

    private var exposesLogin: Bool {
        (server?.url ?? URL(string: address.trimmingCharacters(in: .whitespaces))).map(ServerAddress.exposesLogin) ?? false
    }

    @ViewBuilder private var connectSections: some View {
        Section {
            TextField("https://books.example.com", text: $address)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(server != nil)
            if server != nil {
                Button("Change Server") {
                    server = nil
                    errorMessage = nil
                }
            }
        } header: {
            Text("Audiobookshelf server")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if exposesLogin {
                    Label("This address isn't encrypted (http), so your login can be read by anyone on the way to your server. Use https if your server supports it.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                if server == nil {
                    Text("Your own Audiobookshelf server. Books play in Bzide, and where you are in each one is kept on the server, like the other Audiobookshelf apps.")
                }
            }
        }
        if let server {
            signInSection(server.info)
        } else {
            Section {
                Button(isWorking ? "Checking…" : "Continue") { Task { await check() } }
                    .disabled(isWorking || address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        if let errorMessage {
            Section { Text(errorMessage).foregroundStyle(.red) }
        }
    }

    @ViewBuilder private func signInSection(_ info: AudiobookshelfServerInfo) -> some View {
        // A server with password login turned off (SSO only) answers a password
        // attempt with an error, so a password is only offered when it's allowed.
        let allowsPassword = info.allowsPassword
        let effective = allowsPassword ? method : .apiKey
        if info.offersSSO {
            // The server's own wording, and no provider's name: Audiobookshelf
            // talks to whichever identity provider its admin chose.
            Section {
                Button(isWorking ? "Signing in…" : (info.openIDButtonText ?? "Sign in with SSO")) { Task { await signInWithSSO() } }
                    .disabled(isWorking)
            } footer: {
                Text("Opens your server's sign-in page. If you're already signed in there, it takes a moment.")
            }
        }
        Section {
            if allowsPassword {
                Picker("Sign In With", selection: $method) {
                    Text("Password").tag(Method.password)
                    Text("API Key").tag(Method.apiKey)
                }
                .pickerStyle(.segmented)
            }
            if effective == .password {
                TextField("Username", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
                    .textContentType(.password)
            } else {
                SecureField("API Key", text: $apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if !allowsPassword {
                    Text("This server has password sign-in turned off. Use single sign-on above, or an API key.")
                }
                if effective == .apiKey {
                    Text("An API key from the server's settings (Settings > API Keys) signs you in without your password.")
                }
            }
        }
        Section {
            Button(isWorking ? "Signing in…" : "Sign In") { Task { await signIn(usingPassword: effective == .password) } }
                .disabled(isWorking || !canSignIn(usingPassword: effective == .password))
        }
    }

    private func canSignIn(usingPassword: Bool) -> Bool {
        usingPassword ? !username.isEmpty && !password.isEmpty : !apiKey.isEmpty
    }

    private func check() async {
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            server = try await connection.inspect(address: address)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func signIn(usingPassword: Bool) async {
        guard let server else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            if usingPassword {
                try await connection.signIn(address: server.url.absoluteString, username: username, password: password)
            } else {
                try await connection.signIn(address: server.url.absoluteString, apiKey: apiKey)
            }
            // The secrets don't stay in the form once they're in the Keychain.
            password = ""
            apiKey = ""
            self.server = nil
            try? await connection.refreshLibraries()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func signInWithSSO() async {
        guard let server else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            let session = try await connection.beginSSO(address: server.url.absoluteString)
            let callback = try await webSignIn.run(session.loginPageURL, callbackScheme: AudiobookshelfSSO.callbackScheme)
            try await connection.completeSSO(session, callbackURL: callback)
            self.server = nil
            try? await connection.refreshLibraries()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // The user closed the sheet: nothing went wrong.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Connected

    @ViewBuilder private func connectedSections(_ credentials: AudiobookshelfCredentials) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(credentials.username).font(.headline)
                Text(credentials.baseURL.host() ?? credentials.baseURL.absoluteString).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Signed in as \(credentials.username) on \(credentials.baseURL.host() ?? "the server")")
            if connection.libraries.count > 1 {
                Picker("Library", selection: Binding(
                    get: { credentials.libraryID ?? "" },
                    set: { try? connection.selectLibrary($0) }
                )) {
                    ForEach(connection.libraries) { library in
                        Text(library.name).tag(library.id)
                    }
                }
            }
            Button("Disconnect", role: .destructive) { isConfirmingDisconnect = true }
        } header: {
            Text("Audiobookshelf")
        } footer: {
            Text("Your books and where you are in each one stay on your server. Bzide sends it what you play, the same as the Audiobookshelf apps do, and nothing anywhere else.")
        }
        .task { try? await connection.refreshLibraries() }

        Section {
            Picker("Skip Back", selection: Binding(get: { engine.skipBackInterval }, set: { engine.skipBackInterval = $0 })) {
                ForEach(AudiobookEngine.choices(AudiobookEngine.skipBackChoices, including: engine.skipBackInterval), id: \.self) {
                    Text("\(Int($0)) seconds").tag($0)
                }
            }
            Picker("Skip Forward", selection: Binding(get: { engine.skipForwardInterval }, set: { engine.skipForwardInterval = $0 })) {
                ForEach(AudiobookEngine.choices(AudiobookEngine.skipForwardChoices, including: engine.skipForwardInterval), id: \.self) {
                    Text("\(Int($0)) seconds").tag($0)
                }
            }
            Picker("Playback Speed", selection: Binding(get: { engine.rate }, set: { engine.rate = $0 })) {
                ForEach(AudiobookEngine.speedChoices, id: \.self) { Text(BookNowPlayingView.speedText($0)).tag($0) }
            }
        } header: {
            Text("Listening")
        } footer: {
            Text("The skip buttons in the player and on the lock screen jump this far. Speed is also changed in the player, and Bzide remembers it.")
        }
    }
}
