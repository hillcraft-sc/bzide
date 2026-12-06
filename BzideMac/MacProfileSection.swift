import NavidromeCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings > General > Profile: a picture from a file or from Gravatar.
/// (The iPhone's contact card picker has no Mac counterpart.)
struct MacProfileSection: View {
    @Bindable var profile: ProfileModel
    @State private var isChoosingFile = false
    @State private var pickError: String?

    private static let choices: [ProfileModel.Picture] = [.none, .photo, .gravatar]

    var body: some View {
        Section {
            Picker("Picture", selection: $profile.settings.picture) {
                ForEach(Self.choices, id: \.self) { Text($0.title).tag($0) }
            }
            switch profile.settings.picture {
            case .photo, .contactCard:
                HStack {
                    Button(profile.hasPicked(.photo) ? "Choose Another Photo…" : "Choose Photo…") { isChoosingFile = true }
                    Spacer()
                    if profile.hasPicked(.photo), let avatar = profile.avatar { AvatarImage(data: avatar, side: 32) }
                }
                if let pickError { Text(pickError).foregroundStyle(.secondary) }
            case .gravatar:
                TextField("Email", text: $profile.settings.customEmail, prompt: Text(profile.serverEmail ?? "you@example.com"))
                    .autocorrectionDisabled()
                gravatarStatus
            case .none:
                EmptyView()
            }
        } header: {
            Text("Profile")
        } footer: {
            Text(footer)
        }
        // Gravatar is looked up once typing pauses.
        .task(id: "\(profile.settings.picture)|\(profile.settings.customEmail)") {
            if profile.settings.picture == .gravatar {
                try? await Task.sleep(for: .milliseconds(600))
                guard !Task.isCancelled else { return }
            }
            await profile.refresh()
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.image]) { result in
            pickError = nil
            guard case .success(let url) = result else { return }
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), let sized = ProfilePictureSizer.profileJPEG(from: data) else {
                pickError = "That picture couldn't be read. Try another."
                return
            }
            profile.setPicked(sized, for: .photo)
        }
    }

    @ViewBuilder private var gravatarStatus: some View {
        switch profile.lookup {
        case .off: EmptyView()
        case .loading: Text("Looking for your Gravatar…").foregroundStyle(.secondary)
        case .found:
            HStack { Text("Gravatar found"); Spacer(); AvatarImage(data: profile.avatar, side: 32) }
        case .notFound: Text("No Gravatar for this email.").foregroundStyle(.secondary)
        case .noEmail: Text("Your account has no email. Enter one above.").foregroundStyle(.secondary)
        case .invalidEmail: Text("That doesn't look like an email address.").foregroundStyle(.secondary)
        case .failed: Text("Couldn't reach Gravatar. It will try again later.").foregroundStyle(.secondary)
        }
    }

    private var footer: String {
        switch profile.settings.picture {
        case .none, .contactCard:
            return "Choose a picture to show here."
        case .photo:
            return "Bzide copies the picture you pick and can't see anything else on your Mac."
        case .gravatar:
            let base = "Looks up your Gravatar (gravatar.com). This sends a scrambled form (a hash) of the email to Gravatar, never the address itself."
            if let serverEmail = profile.serverEmail { return base + " Leave Email empty to use your account's email (\(serverEmail))." }
            return base
        }
    }
}
