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
    /// Revisión de Apple: el código de prueba no vale.
    case reviewCode
    /// Revisión de Apple: el código es para una cuenta sin bancos de verdad conectados.
    case reviewHasBanks
    /// Pidió muchos extractos a este banco en el último mes (revisión 3: tope por banco, 429).
    case statementsLimit
    /// Pidió muchos extractos en el último mes, entre todos sus bancos (Plaid cobra cada uno; 429).
    case monthlyLimit
    /// Durante la prueba gratis, el tope de bancos conectados (403) o de extractos (429) de la prueba.
    case trialLimit
    /// Conectó demasiados bancos nuevos en 30 días (Plaid cobra cada uno el mes en que se conecta).
    case connectionsLimit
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

    /// Lo que el servidor sabe de los bancos de esta persona (de todas sus empresas): cada conexión, cuáles tienen cuentas
    /// nuevas, hasta cuándo se vio su plan con banco y cuáles se desconectaron por pasar 30 días sin él (canvas 1.5, 5.3
    /// y 5.7).
    struct Snapshot: Sendable {
        let connections: [PlaidConnectionInfo]
        /// `serverID` de las conexiones cuyo banco tiene cuentas que aún no se compartieron.
        let newAccounts: Set<String>
        /// Cuándo venció (o vence) el último plan con banco que se vio.
        let planExpires: Date?
        /// `serverID` → cuándo se desconectó por pasar 30 días sin plan con banco.
        let planDisconnected: [String: Date]
        /// Tras bajar a un plan con menos bancos, los de esta cuenta que pasan del tope (`nil` si caben todos).
        let overLimit: OverLimit?
        /// `serverID` → cuándo se desconectó por pasar del tope del plan tras bajar de plan.
        let overLimitDisconnected: [String: Date]
    }

    /// Revisión externa del 10-dic (2): al bajar a un plan con menos bancos, el servidor desconecta a los 30 días los
    /// conectados más recientemente que pasan del tope, salvo que antes la persona desconecte otros.
    struct OverLimit: Sendable, Equatable {
        /// Cuántos bancos admite el plan.
        let cap: Int
        /// `serverID` de los de esta cuenta que se desconectan.
        let connections: [String]
        /// Cuándo se desconectan.
        let date: Date
    }

    static func snapshot() async throws -> Snapshot {
        try snapshot(from: try await raw("conexiones", [:]))
    }

    /// La respuesta de `conexiones` (aparte, para las pruebas).
    static func snapshot(from data: Data) throws -> Snapshot {
        struct Flag: Decodable { let id: String; let cuentas_nuevas: Bool? }
        struct Gone: Decodable { let id: String; let desconectada_el: Date }
        struct Over: Decodable { let tope: Int; let conexiones: [String]; let el: Date }
        struct Reply: Decodable {
            let conexiones: [PlaidConnectionInfo]
            let plan_vence: Date?
            let desconectadas: [Gone]?
            /// Un servidor anterior no los manda.
            let de_mas: Over?
            let quitadas_por_tope: [Gone]?
        }
        struct Flags: Decodable { let conexiones: [Flag] }
        guard let reply = try? decoder.decode(Reply.self, from: data) else { throw BankServerError.server }
        let flags = (try? decoder.decode(Flags.self, from: data))?.conexiones ?? []
        return Snapshot(connections: reply.conexiones,
                        newAccounts: Set(flags.filter { $0.cuentas_nuevas == true }.map(\.id)),
                        planExpires: reply.plan_vence,
                        planDisconnected: Dictionary((reply.desconectadas ?? []).map { ($0.id, $0.desconectada_el) },
                                                     uniquingKeysWith: { first, _ in first }),
                        overLimit: reply.de_mas.map { OverLimit(cap: $0.tope, connections: $0.conexiones, date: $0.el) },
                        overLimitDisconnected: Dictionary((reply.quitadas_por_tope ?? []).map { ($0.id, $0.desconectada_el) },
                                                          uniquingKeysWith: { first, _ in first }))
    }

    /// Los bancos conectados de esta persona (de todas sus empresas).
    static func connections() async throws -> [PlaidConnectionInfo] {
        try await snapshot().connections
    }

    struct LinkToken: Decodable, Sendable {
        let link_token: String
        /// La página de Plaid para el navegador (Mac).
        let url: URL?
    }

    /// Abre una ventana de Plaid: para conectar un banco nuevo a `company`, para volver a entrar a `reconnect` o, con
    /// `newAccounts`, para elegir otras cuentas de ese banco (canvas 5.3); con `statements`, para dar permiso de extractos
    /// a un banco conectado antes de ellos.
    static func linkToken(company: UUID?, reconnect serverID: String? = nil, newAccounts: Bool = false,
                          statements: Bool = false, browser: Bool, language: String) async throws -> LinkToken {
        var body: [String: Any] = ["idioma": language, "navegador": browser]
        if let company { body["empresa"] = company.uuidString.lowercased() }
        if let serverID { body["conexion"] = serverID }
        if newAccounts { body["cuentas"] = true }
        if statements { body["extractos"] = true }
        return try await call("enlace", body, purchase: true, as: LinkToken.self)
    }

    /// Revisión de Apple: con el código de las notas para el revisor, esta cuenta conecta bancos de prueba de Plaid (el
    /// sandbox) en vez de bancos de verdad. Las demás cuentas no cambian.
    static func useReviewCode(_ code: String) async throws {
        _ = try await raw("revision", ["codigo": code])
    }

    /// Vuelve a traer todo el historial de un banco (al traer una cuenta que antes no se traía o al poner «Traer desde»
    /// más atrás): la app salta lo que ya tiene. Con `accountsSeen`, quita el aviso de cuentas nuevas.
    static func restart(serverID: String, accountsSeen: Bool = false) async throws {
        _ = try await raw("reiniciar", ["conexion": serverID, "cuentas_vistas": accountsSeen], purchase: true)
    }

    /// Ya se eligieron las cuentas nuevas (sin traer ninguna): quita el aviso sin volver a traer nada.
    static func accountsSeen(serverID: String) async throws {
        _ = try await raw("cuentas-vistas", ["conexion": serverID])
    }

    /// Este aparato, para las notificaciones push de los bancos.
    static func registerDevice(token: String, sandbox: Bool, platform: String, language: String) async throws {
        _ = try await raw("aparato", ["token": token, "apns": sandbox ? "sandbox" : "production", "plataforma": platform,
                                      "idioma": language])
    }

    static func forgetDevice(token: String) async throws {
        _ = try await raw("quitar-aparato", ["token": token])
    }

    #if DEBUG
    /// Solo pruebas (sandbox): que Plaid mande un aviso (webhook) de este banco, como si pasara de verdad.
    static func fireTestWebhook(serverID: String, code: String) async throws {
        _ = try await raw("prueba-aviso", ["conexion": serverID, "codigo": code])
    }
    #endif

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
        /// Plaid terminó con un banco y el servidor aún no lo canjeó (`canjear: false`): la app mira si ya está
        /// conectado y, si no, lo conecta con `connect(linkToken:publicToken:)`, como el iPhone.
        case linked(PlaidLinkSuccess)
        /// El servidor de antes de `canjear` lo canjea al terminar y contesta con la conexión entera.
        case connected(PlaidConnectResult)
    }

    /// Mac: cómo va la ventana de Plaid del navegador. Con `canjear: false`, el servidor no canjea el `public_token`:
    /// así un banco que ya está conectado se reconoce antes de crear otra conexión (y de que Plaid la cobre).
    static func browserState(linkToken: String) async throws -> BrowserState {
        let data = try await raw("terminar-navegador", ["link_token": linkToken, "canjear": false], purchase: true)
        return try browserState(from: data)
    }

    /// Lee la respuesta de `terminar-navegador`. Al volver a entrar, `conexion` es solo el id; con un banco nuevo, el
    /// `public_token` con el banco y los últimos dígitos de las cuentas o, si el servidor ya lo canjeó (el de antes), la
    /// conexión entera (`PlaidConnectResult`).
    static func browserState(from data: Data) throws -> BrowserState {
        struct Reply: Decodable {
            let listo: Bool
            let cancelada: Bool?
            let public_token: String?
            let institucion: String?
            let mascaras: [String?]?
        }
        let reply = try decoder.decode(Reply.self, from: data)
        if !reply.listo { return .waiting }
        if reply.cancelada == true { return .cancelled }
        if let token = reply.public_token, !token.isEmpty {
            return .linked(PlaidLinkSuccess(publicToken: token, institution: reply.institucion ?? "",
                                            masks: (reply.mascaras ?? []).compactMap { $0 }))
        }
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

    /// Lo que contesta el servidor al pedir el extracto de un mes (canvas 1.5, página 3).
    enum StatementReply: Sendable {
        /// El PDF, con su `statement_id` de Plaid.
        case ready(id: String, pdf: Data)
        /// Plaid lo está sacando del banco: preguntar otra vez (sin pedirlo) en unos segundos.
        case requesting
        /// Plaid terminó y no está: el banco aún no lo publica.
        case notYet
        /// Plaid no pudo sacarlo.
        case failed
        /// El banco los da, pero se conectó antes de los extractos: hay que dar permiso en la ventana de Plaid.
        case needsPermission
        /// El banco no entrega extractos.
        case notOffered
    }

    /// El extracto de una cuenta del banco que cierra cerca de `closing` («2026-11-30»). Con `request`, si no está, se le
    /// pide a Plaid (cobra por extracto: solo cuando la persona lo pide).
    static func statement(serverID: String, plaidAccountID: String, closing: String, request: Bool) async throws -> StatementReply {
        struct Reply: Decodable { let estado: String; let id: String?; let pdf: String? }
        let reply = try await call("extracto", ["conexion": serverID, "cuenta": plaidAccountID, "fecha": closing, "pedir": request],
                                   purchase: true, as: Reply.self)
        switch reply.estado {
        case "listo":
            guard let id = reply.id, let pdf = reply.pdf.flatMap({ Data(base64Encoded: $0) }), !pdf.isEmpty else {
                throw BankServerError.server
            }
            return .ready(id: id, pdf: pdf)
        case "pidiendo": return .requesting
        case "no_esta": return .notYet
        case "fallo": return .failed
        case "sin_permiso": return .needsPermission
        case "no_da": return .notOffered
        default: throw BankServerError.server
        }
    }

    static func disconnect(serverID: String) async throws {
        _ = try await raw("desconectar", ["conexion": serverID])
    }

    /// Desconecta todos los bancos (también en Plaid) y borra la cuenta de Chirogra. Los libros no se tocan.
    /// `appleCode`: el código que Apple acaba de dar (`AppleAuthorizationCode`), para que el servidor revoque Iniciar
    /// sesión con Apple.
    static func deleteAccount(appleCode: String?) async throws {
        var body: [String: Any] = [:]
        if let appleCode { body["apple_codigo"] = appleCode }
        _ = try await raw("borrar-cuenta", body)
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
        let error = failure(from: data)
        if error == .notSignedIn { ChirograAccount.shared.forget() }
        throw error
    }

    /// El fallo que contesta el servidor (`{ error, plaid? }`), como error de la app.
    static func failure(from data: Data) -> BankServerError {
        struct Failure: Decodable { let error: String?; let plaid: String? }
        let failure = try? decoder.decode(Failure.self, from: data)
        switch failure?.error {
        case "sin_sesion": return .notSignedIn
        case "sin_plan": return .noPlan
        case "tope": return .limit
        case "ocupada": return .busy
        case "pide_login": return .needsLogin
        case "turno_vencido": return .turnExpired
        case "no_existe": return .notFound
        case "banco_apagado": return .disabled
        case "plaid": return .plaid(failure?.plaid ?? "")
        case "plaid_sin_conexion": return .plaid("")
        case "codigo": return .reviewCode
        case "con_bancos": return .reviewHasBanks
        case "limite_extractos": return .statementsLimit
        case "limite_mensual": return .monthlyLimit
        case "limite_prueba": return .trialLimit
        case "limite_conexiones": return .connectionsLimit
        default: return .server
        }
    }
}
