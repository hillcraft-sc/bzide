import SwiftUI

/// Connecting to a Navidrome server, in a plain Mac form.
struct MacSignIn: View {
    let model: AppModel
    /// Off when it's shown to add music to an audiobook-only app.
    var allowsAudiobooks = true
    /// Shown as a Cancel link when the form is a sheet.
    var cancel: (() -> Void)?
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
        ZStack {
            background
            card
        }
        // Over dark artwork, so always the dark look.
        .preferredColorScheme(.dark)
        .sheet(isPresented: $isConnectingBooks) {
            VStack(spacing: 0) {
                AudiobooksPane(model: model).frame(width: 520, height: 460)
                Divider()
                HStack { Spacer(); Button("Done") { isConnectingBooks = false }.keyboardShortcut(.defaultAction) }.padding(12)
            }
        }
    }

    /// The icon's artwork, enlarged and dimmed behind the form.
    private var background: some View {
        Color.black
            .overlay {
                Image("SignInArt")
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 6)
                    .overlay(.black.opacity(0.45))
            }
            .clipped()
            .ignoresSafeArea()
    }

    private var card: some View {
        VStack(spacing: 18) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text("Bzide").font(.system(size: 40, weight: .bold, design: .rounded))
                Text("Connect to your Navidrome server").font(.title3).foregroundStyle(.secondary)
            }
            form
                .frame(width: 400)
            if let error = model.signInError {
                Text(error).foregroundStyle(.red).frame(width: 400)
            }
            Button {
                isConnecting = true
                Task {
                    await model.signIn(serverURL: server, username: username, password: password, apiKey: usesAPIKey ? apiKey : nil)
                    isConnecting = false
                }
            } label: {
                Text("Connect").frame(width: 360)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(!canConnect || isConnecting)
            if isConnecting { ProgressView().controlSize(.small) }
            HStack(spacing: 20) {
                Button("Try the Demo Server") { Task { await model.signInToDemo() } }
                if allowsAudiobooks {
                    Button("Use Audiobookshelf Instead…") { isConnectingBooks = true }
                }
                if let cancel {
                    Button("Cancel", action: cancel)
                }
            }
            .buttonStyle(.link)
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 30)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 22))
        .shadow(color: .black.opacity(0.4), radius: 24, y: 10)
    }

    private var form: some View {
        VStack(spacing: 10) {
            TextField("Server", text: $server, prompt: Text("https://music.example.com"))
            Picker("Sign in with", selection: $usesAPIKey) {
                Text("Password").tag(false)
                Text("API Key").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if usesAPIKey {
                SecureField("API Key", text: $apiKey)
            } else {
                TextField("Username", text: $username)
                SecureField("Password", text: $password)
            }
        }
        .textFieldStyle(.roundedBorder)
        .controlSize(.large)
    }
}
