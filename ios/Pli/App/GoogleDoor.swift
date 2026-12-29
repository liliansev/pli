import AuthenticationServices
import UIKit

/// La page de connexion de Google, ouverte par l'iPhone. Pli ne voit jamais le mot de passe.
@MainActor final class GoogleDoor: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var web: ASWebAuthenticationSession?

    /// Ouvre la page et attend sa réponse.
    func browse(_ page: URL, _ scheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<URL, any Error>) in
            let web = ASWebAuthenticationSession(url: page, callback: .customScheme(scheme)) { @Sendable answer, error in
                if let answer { done.resume(returning: answer) }
                else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { done.resume(throwing: CancellationError()) }
                else { done.resume(throwing: error ?? CancellationError()) }
            }
            web.presentationContextProvider = self
            self.web = web
            web.start()
        }
    }
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            // La page s'ouvre d'un bouton : il y a toujours une fenêtre.
            UIApplication.shared.window ?? ASPresentationAnchor(windowScene: UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }[0])
        }
    }
}
