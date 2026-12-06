import AuthenticationServices
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Shows a web sign-in page in the system's sign-in sheet and waits for it to
/// send the user back to the app. The sheet shares Safari's sign-ins, so a user
/// already signed in to their identity provider there isn't asked again.
@MainActor
final class WebSignIn {
    /// Kept while the sheet is up (the sheet only holds its provider weakly).
    private var presenter: Presenter?
    private var session: ASWebAuthenticationSession?

    /// The address the page returned to. Throws `ASWebAuthenticationSessionError`
    /// (code `.canceledLogin`) if the user closed the sheet.
    func run(_ url: URL, callbackScheme: String) async throws -> URL {
        // The window to show the sheet over; without one there's nowhere to show it.
        guard let anchor = Self.anchor() else {
            throw ASWebAuthenticationSessionError(.presentationContextNotProvided)
        }
        let presenter = Presenter(anchor: anchor)
        self.presenter = presenter
        return try await withCheckedThrowingContinuation { continuation in
            let session = Self.makeSession(url: url, callbackScheme: callbackScheme, continuation: continuation)
            session.presentationContextProvider = presenter
            self.session = session
            if !session.start() {
                continuation.resume(throwing: ASWebAuthenticationSessionError(.presentationContextNotProvided))
            }
        }
    }

    private static func anchor() -> ASPresentationAnchor? {
        #if canImport(UIKit)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return nil }
        return scene.windows.first(where: \.isKeyWindow) ?? ASPresentationAnchor(windowScene: scene)
        #else
        NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first
        #endif
    }

    /// Built outside main-actor code: the sheet calls its completion handler
    /// from wherever it likes, so it must not be main-actor isolated.
    nonisolated private static func makeSession(
        url: URL, callbackScheme: String, continuation: CheckedContinuation<URL, any Error>
    ) -> ASWebAuthenticationSession {
        ASWebAuthenticationSession(url: url, callback: .customScheme(callbackScheme)) { @Sendable callback, error in
            if let callback {
                continuation.resume(returning: callback)
            } else {
                continuation.resume(throwing: error ?? ASWebAuthenticationSessionError(.canceledLogin))
            }
        }
    }

    @MainActor
    private final class Presenter: NSObject, ASWebAuthenticationPresentationContextProviding {
        private let anchor: ASPresentationAnchor

        init(anchor: ASPresentationAnchor) {
            self.anchor = anchor
        }

        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            anchor
        }
    }
}
