import SwiftUI
#if canImport(LinkKit)
import LinkKit
#endif

// La ventana de Plaid en el iPhone y el iPad (LinkKit). Va en su propio archivo porque LinkKit trae sus propios
// `Environment` y `Account`, que chocan con los de SwiftUI y los de Chirogra en cualquier archivo que lo importe. En el
// Mac no hay LinkKit: Plaid se abre en el navegador (`BankBrowserWaitView`) y este modificador no hace nada.

/// Una ventana de Plaid por abrir, con su `link_token`.
struct PlaidLinkRequest: Identifiable, Equatable {
    let id = UUID()
    let linkToken: String
}

/// Lo que devuelve Plaid al terminar (LinkKit; en el Mac, `terminar-navegador` con `canjear: false`): el
/// `public_token` y, antes de canjearlo, qué banco y qué cuentas se eligieron (revisión 3: para no conectar otra vez un
/// banco que ya está).
struct PlaidLinkSuccess: Equatable {
    let publicToken: String
    let institution: String
    /// Los últimos dígitos de las cuentas compartidas (los que el banco da).
    let masks: [String]
}

extension View {
    /// Abre la ventana de Plaid cuando `request` tiene valor. `onSuccess` recibe el `public_token` con el banco y las
    /// cuentas elegidas; `onExit`, el mensaje de error de Plaid si lo hubo (sin error = la persona la cerró) y el nombre
    /// del banco si llegó a elegirlo.
    func plaidLink(_ request: Binding<PlaidLinkRequest?>, onSuccess: @escaping (PlaidLinkSuccess) -> Void,
                   onExit: @escaping (_ message: String?, _ institution: String?) -> Void) -> some View {
        modifier(PlaidLinkModifier(request: request, onSuccess: onSuccess, onExit: onExit))
    }
}

private struct PlaidLinkModifier: ViewModifier {
    @Binding var request: PlaidLinkRequest?
    let onSuccess: (PlaidLinkSuccess) -> Void
    let onExit: (String?, String?) -> Void
    #if canImport(LinkKit)
    @SwiftUI.State private var session: PlaidLinkSession?
    #endif

    func body(content: Content) -> some View {
        #if canImport(LinkKit)
        content
            .onChange(of: request) { _, request in
                guard let request else { return }
                open(request)
            }
            .fullScreenCover(item: $session) { session in PlaidLinkSheet(session) }
        #else
        content
        #endif
    }

    #if canImport(LinkKit)
    private func open(_ request: PlaidLinkRequest) {
        let configuration = LinkTokenConfiguration(
            token: request.linkToken,
            onSuccess: { success in
                session = nil
                self.request = nil
                onSuccess(PlaidLinkSuccess(publicToken: success.publicToken, institution: success.metadata.institution.name,
                                           masks: success.metadata.accounts.compactMap(\.mask)))
            },
            onExit: { exit in
                session = nil
                self.request = nil
                onExit(exit.error?.errorMessage, exit.metadata.institution?.name)
            },
            onEvent: nil, onLoad: nil)
        do {
            session = try Plaid.createPlaidLinkSession(configuration: configuration)
        } catch {
            self.request = nil
            onExit(error.localizedDescription, nil)
        }
    }
    #endif
}
