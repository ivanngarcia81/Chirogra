import Foundation

// El banco con Plaid (1.5, docs/PLAN-1.5.md): lo que devuelve la función `banco` del servidor y cómo se convierte en
// movimientos normalizados (`BankStatementLine`). Plaid es una fuente más: la deduplicación, las reglas, «Por revisar»
// y la conciliación no cambian (`Bookkeeper+Banking.swift`).

/// Cómo está un banco conectado.
public enum BankConnectionStatus: String, CaseIterable, Sendable, Codable {
    /// Trae movimientos.
    case active
    /// El banco pide volver a entrar (cambió la contraseña, caducó el permiso…): modo actualizar de Plaid.
    case needsLogin
    /// Se desconectó (en este aparato o en otro): ya no trae nada; lo traído se queda.
    case disconnected

    /// El `estado` del servidor (`activa`, `pide_login`, `desconectada`).
    public init(server: String) {
        switch server {
        case "pide_login": self = .needsLogin
        case "desconectada": self = .disconnected
        default: self = .active
        }
    }
}

/// Producción, o sandbox de Plaid (solo las pruebas de la app Debug).
public enum BankConnectionEnvironment: String, CaseIterable, Sendable, Codable {
    case production, sandbox
}

/// Cómo va Plaid trayendo el historial de un banco recién conectado.
public enum BankHistoryStatus: String, CaseIterable, Sendable, Codable {
    /// Todavía no hay movimientos: Plaid los está pidiendo al banco.
    case fetching
    /// Ya están los últimos 30 días; sigue trayendo lo anterior.
    case initial
    /// Ya está todo el historial.
    case complete

    /// El `historial` del servidor (`trayendo`, `inicial`, `completo`).
    public init(server: String) {
        switch server {
        case "inicial": self = .initial
        case "completo": self = .complete
        default: self = .fetching
        }
    }
}

// MARK: - Lo que contesta el servidor

/// Una conexión tal como la cuenta el servidor.
public struct PlaidConnectionInfo: Decodable, Sendable, Equatable {
    public var id: String
    public var company: String?
    public var institution: String
    public var status: String
    public var error: String?
    public var history: String
    public var syncedAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, company = "empresa", institution = "institucion", status = "estado", error, history = "historial"
        case syncedAt = "sincronizada"
    }

    public init(id: String, company: String? = nil, institution: String, status: String = "activa", error: String? = nil,
                history: String = "trayendo", syncedAt: Date? = nil) {
        self.id = id
        self.company = company
        self.institution = institution
        self.status = status
        self.error = error
        self.history = history
        self.syncedAt = syncedAt
    }
}

/// Una cuenta del banco (cheques, ahorro o tarjeta). Importes en centavos con el signo de Plaid.
public struct PlaidAccount: Decodable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var officialName: String
    public var mask: String
    public var type: String
    public var subtype: String
    public var currency: String
    /// En una cuenta de banco, el dinero que hay; en una tarjeta, lo que se debe (positivo).
    public var current: Int64?
    public var available: Int64?
    public var limit: Int64?

    enum CodingKeys: String, CodingKey {
        case id, name = "nombre", officialName = "oficial", mask = "mascara", type = "tipo", subtype = "subtipo"
        case currency = "moneda", current = "saldo", available = "disponible", limit = "limite"
    }

    public init(id: String, name: String, officialName: String = "", mask: String = "", type: String, subtype: String,
                currency: String = "USD", current: Int64? = nil, available: Int64? = nil, limit: Int64? = nil) {
        self.id = id
        self.name = name
        self.officialName = officialName
        self.mask = mask
        self.type = type
        self.subtype = subtype
        self.currency = currency
        self.current = current
        self.available = available
        self.limit = limit
    }

    public var isCreditCard: Bool { type == "credit" }
}

/// Un movimiento ya asentado. `amount` ya viene en centavos con el signo de los libros (debe − haber de la cuenta):
/// positivo = entra en el banco o abono a la tarjeta; negativo = sale del banco o compra con la tarjeta.
public struct PlaidTransaction: Decodable, Sendable, Equatable {
    public var id: String
    public var accountID: String
    /// «AAAA-MM-DD», el día en que el banco lo asentó.
    public var date: String
    public var amount: Int64
    public var currency: String
    /// Descripción que da Plaid («Uber 063015 SF**POOL**»), ya algo limpia.
    public var name: String
    /// Descripción tal como viene del banco, si Plaid la tiene.
    public var originalDescription: String
    /// Comercio («Uber»), si Plaid lo reconoce.
    public var merchant: String
    public var checkNumber: String
    /// Dirección del logo del comercio (PNG de 100×100 de Plaid), si lo hay. Opcional: el servidor de antes no lo manda.
    public var logoURL: String?
    /// Categoría de Plaid (`FOOD_AND_DRINK`, `TRANSFER_OUT`…), si la hay. Opcional, como el logo.
    public var category: String?

    enum CodingKeys: String, CodingKey {
        case id, accountID = "cuenta", date = "fecha", amount = "monto", currency = "moneda", name = "nombre"
        case originalDescription = "original", merchant = "comercio", checkNumber = "cheque", logoURL = "logo"
        case category = "categoria"
    }

    public init(id: String, accountID: String, date: String, amount: Int64, currency: String = "USD", name: String,
                originalDescription: String = "", merchant: String = "", checkNumber: String = "", logoURL: String? = nil,
                category: String? = nil) {
        self.id = id
        self.accountID = accountID
        self.date = date
        self.amount = amount
        self.currency = currency
        self.name = name
        self.originalDescription = originalDescription
        self.merchant = merchant
        self.checkNumber = checkNumber
        self.logoURL = logoURL
        self.category = category
    }

    /// El día, al inicio del día en `calendar` (como los extractos importados a mano).
    public func day(in calendar: Calendar) -> Date? {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// El movimiento normalizado: la descripción de Plaid, el comercio como beneficiario, la del banco en la nota, el
    /// logo y la categoría del comercio, y el id de Plaid como `externalID` (con él no se importa dos veces). Del logo
    /// solo vale una dirección `https`.
    public func statementLine(calendar: Calendar) -> BankStatementLine? {
        // Un importe imposible (más de $100 mil millones) no entra en los libros: se salta como uno sin fecha.
        guard let day = day(in: calendar), Money.isWithinLimit(amount) else { return nil }
        let details = name.isEmpty ? originalDescription : name
        let memo = originalDescription == details ? "" : originalDescription
        let logo = logoURL.flatMap { URL(string: $0) }.flatMap { $0.scheme == "https" && $0.host != nil ? $0.absoluteString : nil }
        return BankStatementLine(date: day, amount: amount, details: details, payee: merchant, memo: memo,
                                 checkNumber: checkNumber, externalID: id, merchantLogoURL: logo ?? "",
                                 merchantCategory: String((category ?? "").prefix(60)))
    }
}

/// Lo que devuelve `sincronizar`: lo nuevo desde la última vez y los saldos. Hay que escribirlo y después confirmar el
/// turno; si no se confirma, la siguiente sincronización lo vuelve a mandar (y la app salta lo que ya tiene).
public struct PlaidSyncPage: Decodable, Sendable, Equatable {
    public var turn: String
    public var added: [PlaidTransaction]
    public var modified: [PlaidTransaction]
    public var removed: [String]
    public var accounts: [PlaidAccount]
    public var history: String

    enum CodingKeys: String, CodingKey {
        case turn = "turno", added = "altas", modified = "cambios", removed = "bajas", accounts = "cuentas"
        case history = "historial"
    }

    public init(turn: String, added: [PlaidTransaction] = [], modified: [PlaidTransaction] = [], removed: [String] = [],
                accounts: [PlaidAccount] = [], history: String = "completo") {
        self.turn = turn
        self.added = added
        self.modified = modified
        self.removed = removed
        self.accounts = accounts
        self.history = history
    }
}

/// Lo que devuelve `conectar` (y `terminar-navegador` cuando termina): la conexión nueva y sus cuentas.
public struct PlaidConnectResult: Decodable, Sendable, Equatable {
    public var connection: PlaidConnectionInfo
    /// Logo PNG en base64, vacío si el banco no lo da.
    public var logo: String
    public var color: String
    public var accounts: [PlaidAccount]

    enum CodingKeys: String, CodingKey {
        case connection = "conexion", logo, color, accounts = "cuentas"
    }

    public init(connection: PlaidConnectionInfo, logo: String = "", color: String = "", accounts: [PlaidAccount]) {
        self.connection = connection
        self.logo = logo
        self.color = color
        self.accounts = accounts
    }
}
