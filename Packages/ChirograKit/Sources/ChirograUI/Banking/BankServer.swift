import ChirograCore
import Foundation

// MARK: - La función `banco` del servidor (1.5, docs/PLAN-1.5.md; `servidor/supabase/functions/banco`)
//
// Cada llamada lleva la sesión de Chirogra (`ChirograAccount`) y, para conectar y sincronizar, la compra firmada del
// plan con banco. Las pruebas de la app Debug (`-qa.bancoPrueba <secreto>`) mandan la cabecera de pruebas: el servidor
// trabaja entonces en el sandbox de Plaid, con o sin sesión.

enum BankServerError: Error, Equatable {
    /// Hace falta iniciar sesión con Apple.
    case notSignedIn
    case offline
    /// La suscripción no trae el banco (o venció).
    case noPlan
    /// Ya están conectados todos los bancos que admite el plan.
    case limit
    /// Otro aparato está trayendo los movimientos de este banco.
    case busy
    /// El banco pide volver a entrar.
    case needsLogin
    /// Otro aparato sincronizó mientras tanto: lo escrito vale, la siguiente vez sigue desde donde dejó el otro.
    case turnExpired
    /// La conexión ya no existe en el servidor (se desconectó desde otro aparato).
    case notFound
    /// El banco está apagado en el servidor (faltan las llaves de Plaid).
    case disabled
    /// Plaid devolvió un error (`INSTITUTION_DOWN`…).
    case plaid(String)
    case server
}

enum BankServer {
    static let endpoint = ChirograAccount.project.appending(path: "functions/v1/banco")

    /// Las pruebas de la app Debug: en el sandbox de Plaid.
    static var testSecret: String? {
        #if DEBUG
        if let secret = UserDefaults.standard.string(forKey: "qa.bancoPrueba"), !secret.isEmpty { return secret }
        #endif
        return nil
    }

    static var environment: BankConnectionEnvironment { testSecret == nil ? .production : .sandbox }

    // MARK: Acciones

    /// Los bancos conectados de esta persona (de todas sus empresas).
    static func connections() async throws -> [PlaidConnectionInfo] {
        struct Reply: Decodable { let conexiones: [PlaidConnectionInfo] }
        return try await call("conexiones", as: Reply.self).conexiones
    }

    struct LinkToken: Decodable, Sendable {
        let link_token: String
        /// La página de Plaid para el navegador (Mac).
        let url: URL?
    }

    /// Abre una ventana de Plaid: para conectar un banco nuevo a `company`, o para volver a entrar a `reconnect`.
    static func linkToken(company: UUID?, reconnect serverID: String? = nil, browser: Bool, language: String) async throws -> LinkToken {
        var body: [String: Any] = ["idioma": language, "navegador": browser]
        if let company { body["empresa"] = company.uuidString.lowercased() }
        if let serverID { body["conexion"] = serverID }
        return try await call("enlace", body, purchase: true, as: LinkToken.self)
    }

    /// iPhone y iPad: Plaid terminó en la app con este `public_token`.
    static func connect(linkToken: String, publicToken: String) async throws -> PlaidConnectResult {
        try await call("conectar", ["link_token": linkToken, "public_token": publicToken], purchase: true,
                       as: PlaidConnectResult.self)
    }

    enum BrowserState: Sendable {
        case waiting
        case cancelled
        /// Volvió a entrar al banco (modo actualizar).
        case reconnected
        case connected(PlaidConnectResult)
    }

    /// Mac: cómo va la ventana de Plaid del navegador.
    static func browserState(linkToken: String) async throws -> BrowserState {
        // Al volver a entrar, `conexion` es solo el id; al conectar, la conexión entera (`PlaidConnectResult`).
        struct Reply: Decodable {
            let listo: Bool
            let cancelada: Bool?
        }
        let data = try await raw("terminar-navegador", ["link_token": linkToken], purchase: true)
        let reply = try decoder.decode(Reply.self, from: data)
        if !reply.listo { return .waiting }
        if reply.cancelada == true { return .cancelled }
        if let result = try? decoder.decode(PlaidConnectResult.self, from: data), !result.connection.id.isEmpty {
            return .connected(result)
        }
        return .reconnected
    }

    /// Solo pruebas (sandbox): conecta el banco falso de Plaid sin abrir su ventana.
    static func connectTest(company: UUID?, user: String = "user_transactions_dynamic") async throws -> PlaidConnectResult {
        var body: [String: Any] = ["usuario_prueba": user]
        if let company { body["empresa"] = company.uuidString.lowercased() }
        return try await call("conectar-prueba", body, as: PlaidConnectResult.self)
    }

    /// Lo nuevo desde la última vez. Después de escribirlo, `confirm` con su turno.
    static func sync(serverID: String) async throws -> PlaidSyncPage {
        try await call("sincronizar", ["conexion": serverID], purchase: true, as: PlaidSyncPage.self)
    }

    static func confirm(serverID: String, turn: String) async throws {
        _ = try await raw("confirmar", ["conexion": serverID, "turno": turn])
    }

    /// El saldo al momento (cuesta en Plaid: solo cuando la persona lo pide).
    static func balances(serverID: String) async throws -> [PlaidAccount] {
        struct Reply: Decodable { let cuentas: [PlaidAccount] }
        return try await call("saldo", ["conexion": serverID], purchase: true, as: Reply.self).cuentas
    }

    static func disconnect(serverID: String) async throws {
        _ = try await raw("desconectar", ["conexion": serverID])
    }

    /// Desconecta todos los bancos (también en Plaid) y borra la cuenta de Chirogra. Los libros no se tocan.
    static func deleteAccount() async throws {
        _ = try await raw("borrar-cuenta", [:])
    }

    // MARK: Llamada

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let withFraction = ISO8601DateFormatter()
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "fecha \(text)"))
        }
        return decoder
    }()

    private static func call<T: Decodable>(_ action: String, _ body: [String: Any] = [:], purchase: Bool = false,
                                           as type: T.Type) async throws -> T {
        let data = try await raw(action, body, purchase: purchase)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw BankServerError.server
        }
    }

    private static func raw(_ action: String, _ body: [String: Any], purchase: Bool = false) async throws -> Data {
        var request = URLRequest(url: endpoint, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let token = try? await ChirograAccount.shared.validAccessToken()
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let testSecret { request.setValue(testSecret, forHTTPHeaderField: "x-chirogra-prueba") }
        guard token != nil || testSecret != nil else { throw BankServerError.notSignedIn }

        var payload = body
        payload["accion"] = action
        if purchase, testSecret == nil, let proof = await AssistantServer.purchaseProof() { payload["compra"] = proof }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            // Cancelada (la tarea de la pantalla que la pidió): no es estar sin internet.
            throw CancellationError()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw BankServerError.offline
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 200 { return data }
        struct Failure: Decodable { let error: String?; let plaid: String? }
        let failure = try? decoder.decode(Failure.self, from: data)
        switch failure?.error {
        case "sin_sesion":
            ChirograAccount.shared.forget()
            throw BankServerError.notSignedIn
        case "sin_plan": throw BankServerError.noPlan
        case "tope": throw BankServerError.limit
        case "ocupada": throw BankServerError.busy
        case "pide_login": throw BankServerError.needsLogin
        case "turno_vencido": throw BankServerError.turnExpired
        case "no_existe": throw BankServerError.notFound
        case "banco_apagado": throw BankServerError.disabled
        case "plaid": throw BankServerError.plaid(failure?.plaid ?? "")
        case "plaid_sin_conexion": throw BankServerError.plaid("")
        default: throw BankServerError.server
        }
    }
}
