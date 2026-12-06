import CryptoKit
import Foundation
import Security
#if canImport(UIKit)
import UIKit
#endif

// MARK: - La cuenta de Chirogra (1.5, docs/PLAN-1.5.md)
//
// Solo para el banco: Iniciar sesión con Apple, y con el token de Apple una sesión de Supabase Auth en el proyecto
// «Chirogra». La sesión se guarda en el llavero de ESTE aparato (no se sincroniza: cada aparato inicia sesión una vez;
// compartir el token de renovación entre aparatos haría que se invalidaran unos a otros). Quien no usa el banco nunca
// ve nada de esto.

/// Una sesión de Supabase Auth.
struct ChirograSession: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userID: String
    /// El correo que dio Apple (puede ser el oculto, «…@privaterelay.appleid.com»), o vacío.
    var email: String
}

enum ChirograAccountError: Error, Equatable {
    case offline
    /// Apple no dio el token de identidad.
    case apple
    /// Supabase no aceptó el token o la sesión caducó del todo: hay que volver a iniciar sesión.
    case rejected
    case server
}

@MainActor @Observable
final class ChirograAccount {
    static let shared = ChirograAccount()

    /// El proyecto de Supabase «Chirogra» y su llave publicable (es pública: identifica el proyecto, no da permisos).
    static let project = URL(string: "https://nybetiuxfzkbfoijssfo.supabase.co")!
    static let publishableKey = "sb_publishable_tI_YmOADydL-cmymaF9Gsg_UkOwrgwZ"

    private(set) var session: ChirograSession?
    var isSignedIn: Bool { session != nil }

    /// «iPhone», «iPad» o «Mac»: la sesión es de cada aparato («Iniciar sesión en este iPad»).
    static var deviceKind: String {
        #if os(macOS)
        String(localized: "Mac")
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? String(localized: "iPad") : String(localized: "iPhone")
        #endif
    }

    @ObservationIgnored private var refreshing: Task<ChirograSession, Error>?

    private init() {
        session = Keychain.load()
        #if DEBUG
        // `-qa.sesionFalsa <correo>`: una sesión de mentira (no se guarda) para ver Ajustes › Cuenta de Chirogra en el
        // simulador, donde no se puede iniciar sesión con Apple. Con `-qa.bancoPrueba`, del mismo dueño que los bancos de
        // prueba.
        if let email = UserDefaults.standard.string(forKey: "qa.sesionFalsa") {
            session = ChirograSession(accessToken: "qa", refreshToken: "qa", expiresAt: .distantFuture, userID: "", email: email)
        }
        #endif
    }

    // MARK: Iniciar sesión con Apple

    /// Un nonce al azar para una petición de Apple: Apple recibe su SHA-256 y Supabase el original, y comprueba que
    /// casan (así un token de Apple robado no sirve para otra petición).
    static func makeNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Con el token de identidad que dio Apple, abre la sesión de Chirogra.
    func signIn(identityToken: String, nonce: String) async throws {
        let body: [String: Any] = ["provider": "apple", "id_token": identityToken, "nonce": nonce]
        let session = try await Self.tokenRequest(grantType: "id_token", body: body)
        store(session)
    }

    /// El token para llamar al servidor, renovado si está por caducar. Si la renovación falla porque Supabase ya no
    /// acepta la sesión, se cierra (hay que volver a iniciar sesión).
    func validAccessToken() async throws -> String? {
        guard let session else { return nil }
        if session.expiresAt.timeIntervalSinceNow > 60 { return session.accessToken }
        if let refreshing { return try await refreshing.value.accessToken }
        let task = Task { try await Self.tokenRequest(grantType: "refresh_token", body: ["refresh_token": session.refreshToken]) }
        refreshing = task
        defer { refreshing = nil }
        do {
            let renewed = try await task.value
            store(renewed)
            return renewed.accessToken
        } catch ChirograAccountError.rejected {
            forget()
            throw ChirograAccountError.rejected
        }
    }

    /// Cierra la sesión en este aparato (los bancos siguen conectados y los demás aparatos, con su sesión).
    func signOut() async {
        if let token = session?.accessToken {
            var request = URLRequest(url: Self.project.appending(path: "auth/v1/logout").appending(queryItems: [.init(name: "scope", value: "local")]))
            request.httpMethod = "POST"
            request.setValue(Self.publishableKey, forHTTPHeaderField: "apikey")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try? await URLSession.shared.data(for: request)
        }
        forget()
    }

    /// Olvida la sesión sin avisar al servidor (cuenta ya borrada, o sesión rechazada).
    func forget() {
        session = nil
        Keychain.delete()
    }

    private func store(_ session: ChirograSession) {
        self.session = session
        Keychain.save(session)
    }

    // MARK: Supabase Auth

    private struct TokenReply: Decodable {
        let access_token: String
        let refresh_token: String
        let expires_in: Double
        let user: User
        struct User: Decodable {
            let id: String
            let email: String?
        }
    }

    private static func tokenRequest(grantType: String, body: [String: Any]) async throws -> ChirograSession {
        var request = URLRequest(url: project.appending(path: "auth/v1/token").appending(queryItems: [.init(name: "grant_type", value: grantType)]),
                                 timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(publishableKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw ChirograAccountError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let reply = try? JSONDecoder().decode(TokenReply.self, from: data) else {
            throw (400..<500).contains(status) ? ChirograAccountError.rejected : ChirograAccountError.server
        }
        return ChirograSession(accessToken: reply.access_token, refreshToken: reply.refresh_token,
                               expiresAt: Date().addingTimeInterval(reply.expires_in), userID: reply.user.id,
                               email: reply.user.email ?? "")
    }

    // MARK: Llavero

    private enum Keychain {
        static let service = "com.chirogra.cuenta"
        static let account = "sesion"

        static var query: [String: Any] {
            [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
             kSecAttrAccount as String: account, kSecUseDataProtectionKeychain as String: true]
        }

        static func load() -> ChirograSession? {
            var q = query
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
            return try? JSONDecoder().decode(ChirograSession.self, from: data)
        }

        static func save(_ session: ChirograSession) {
            guard let data = try? JSONEncoder().encode(session) else { return }
            delete()
            var q = query
            q[kSecValueData as String] = data
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(q as CFDictionary, nil)
        }

        static func delete() {
            SecItemDelete(query as CFDictionary)
        }
    }
}
