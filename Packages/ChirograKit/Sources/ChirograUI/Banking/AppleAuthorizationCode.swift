import AuthenticationServices
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Revocar Iniciar sesión con Apple al borrar la cuenta (docs/PLAN-1.5.md)
//
// Apple exige que, al borrar la cuenta, se revoque el permiso de Iniciar sesión con Apple. Justo antes de borrar, la
// app le pide a Apple un código de autorización nuevo (la persona lo confirma con Face ID, Touch ID o su contraseña) y
// lo manda al servidor con `borrar-cuenta`; el servidor lo cambia por un token y lo revoca (`banco/apple-id.ts`). Así
// el servidor nunca guarda tokens de Apple.

/// Pide a Apple un código de autorización de un solo uso (caduca a los 5 minutos).
@MainActor
final class AppleAuthorizationCode: NSObject, ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<String?, Error>?
    private var controller: ASAuthorizationController?

    /// El código, o `nil` si la persona canceló.
    static func request() async throws -> String? {
        let helper = AppleAuthorizationCode()
        return try await helper.run()
    }

    private func run() async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: [ASAuthorizationAppleIDProvider().createRequest()])
            controller.delegate = self
            controller.presentationContextProvider = self
            self.controller = controller
            controller.performRequests()
        }
    }

    private func finish(_ result: Result<String?, Error>) {
        continuation?.resume(with: result)
        continuation = nil
        controller = nil
    }

    func authorizationController(controller: ASAuthorizationController,
                                 didCompleteWithAuthorization authorization: ASAuthorization) {
        if let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
           let data = credential.authorizationCode, let code = String(data: data, encoding: .utf8), !code.isEmpty {
            finish(.success(code))
        } else {
            finish(.failure(ChirograAccountError.apple))
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        if (error as? ASAuthorizationError)?.code == .canceled {
            finish(.success(nil))
        } else {
            finish(.failure(ChirograAccountError.apple))
        }
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        #if canImport(UIKit)
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first ?? ASPresentationAnchor()
        #else
        return NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
        #endif
    }
}
