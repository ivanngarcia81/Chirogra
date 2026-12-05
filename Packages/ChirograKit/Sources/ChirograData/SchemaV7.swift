import ChirograCore
import Foundation
import SwiftData

// Esquema 7.0.0 (5-dic-2026, versión 1.5; docs/PLAN-1.5.md y docs/DATOS-V7.md). El banco con Plaid. Solo añade modelos,
// sin relaciones y con valor por defecto u opcional en todo: CloudKit lo admite y la migración es ligera. Los demás
// modelos son los del 6, sin cambios (hashes congelados en `FrozenSchemaTests.hashesV6`).
//
// `Account` no cambia: tiene relaciones (líneas del diario, cuenta madre) y cambiarla arrastraría otras clases. Lo del
// banco va aparte y guarda los `id` de lo que toca, como la agenda. `BankTransaction` tampoco cambia: los movimientos de
// Plaid son `sourceRaw = plaid` con `externalID = transaction_id`, y el comercio va en `payee`.
//
// - `BankConnection`: un banco conectado (un Item de Plaid). Lo que manda está en el servidor (`banco.conexiones`); aquí
//   va lo que los aparatos necesitan saber sin preguntar: cuál es (`serverID`), de qué banco y cómo estaba.
// - `BankFeed`: cada cuenta de ese banco y la cuenta de los libros a la que van sus movimientos, desde qué día, y el
//   último saldo que dio el banco.
// - `BankStatementDocument`: el PDF de un extracto mensual bajado de Plaid.

public enum SchemaV7: VersionedSchema {
    public static let versionIdentifier = Schema.Version(7, 0, 0)

    /// Los modelos que este esquema añade (la migración 3 → 4 trabaja sin ellos: `CompanyOwnership.ownedTypesV4`).
    static let addedTypes: Set<ObjectIdentifier> = [
        ObjectIdentifier(BankConnection.self), ObjectIdentifier(BankFeed.self), ObjectIdentifier(BankStatementDocument.self),
    ]

    public static var models: [any PersistentModel.Type] {
        SchemaV6.models + [BankConnection.self, BankFeed.self, BankStatementDocument.self]
    }

    /// Un banco conectado con Plaid (un Item: un inicio de sesión en un banco, con todas sus cuentas).
    @Model
    public final class BankConnection {
        public var id: UUID = UUID()
        /// Empresa a la que pertenece (`Company.id`). `nil` = registro huérfano: cuenta como de la empresa principal.
        public var companyID: UUID?
        /// Id de la conexión en el servidor de Chirogra (`banco.conexiones.id`).
        public var serverID: String = ""
        /// `production` o `sandbox` (las pruebas de la app Debug): no se mezclan.
        public var environment: String = BankConnectionEnvironment.production.rawValue
        /// La cuenta de Chirogra que lo conectó (id de usuario del servidor). Un aparato con otra cuenta no lo toca: el
        /// servidor no se lo enseña, pero eso no quiere decir que se haya desconectado.
        public var ownerID: String = ""
        public var institutionName: String = ""
        /// Logo del banco en PNG, si Plaid lo da (si no, se pinta la inicial).
        public var logo: Data?
        /// Color del banco («#0A4A8F»), si Plaid lo da.
        public var colorHex: String = ""
        public var statusRaw: String = BankConnectionStatus.active.rawValue
        /// Último error de Plaid (`ITEM_LOGIN_REQUIRED`…), vacío si no hay.
        public var lastErrorCode: String = ""
        /// Cómo va Plaid trayendo el historial (`BankHistoryStatus`).
        public var historyRaw: String = BankHistoryStatus.fetching.rawValue
        public var lastSyncAt: Date?
        public var connectedAt: Date = Date()

        // En una sola línea: `scripts/gen-backup.py` lee así los inicializadores.
        public init(serverID: String, institutionName: String, environment: BankConnectionEnvironment = .production, ownerID: String = "") {
            self.serverID = serverID
            self.institutionName = institutionName
            self.environment = environment.rawValue
            self.ownerID = ownerID
        }

        public var status: BankConnectionStatus {
            get { BankConnectionStatus(rawValue: statusRaw) ?? .active }
            set { statusRaw = newValue.rawValue }
        }

        public var history: BankHistoryStatus {
            get { BankHistoryStatus(rawValue: historyRaw) ?? .fetching }
            set { historyRaw = newValue.rawValue }
        }
    }

    /// Una cuenta del banco conectado y adónde van sus movimientos en los libros.
    @Model
    public final class BankFeed {
        public var id: UUID = UUID()
        public var companyID: UUID?
        /// El banco (`BankConnection.id`).
        public var connectionID: UUID?
        /// `account_id` de Plaid.
        public var plaidAccountID: String = ""
        public var name: String = ""
        public var officialName: String = ""
        /// Los últimos dígitos («4321»).
        public var mask: String = ""
        /// `type` y `subtype` de Plaid (`depository`/`checking`, `credit`/`credit card`…).
        public var plaidType: String = ""
        public var plaidSubtype: String = ""
        public var currency: String = "USD"
        /// Cuenta de los libros (banco o tarjeta) a la que van sus movimientos; `nil` = esta cuenta no se trae.
        public var accountID: UUID?
        /// Primer día que se trae: lo anterior ya está en los libros (importado a mano o en el saldo inicial).
        public var importFrom: Date = Date()
        /// Último saldo que dio el banco, en centavos con el signo de Plaid (en la tarjeta, positivo = lo que se debe).
        public var currentBalance: Int64?
        public var availableBalance: Int64?
        public var creditLimit: Int64?
        public var balanceAt: Date?
        public var createdAt: Date = Date()

        public init(plaidAccountID: String, name: String, mask: String, plaidType: String, plaidSubtype: String) {
            self.plaidAccountID = plaidAccountID
            self.name = name
            self.mask = mask
            self.plaidType = plaidType
            self.plaidSubtype = plaidSubtype
        }

        /// Tarjeta de crédito (sus saldos y movimientos van con el signo de un pasivo).
        public var isCreditCard: Bool { plaidType == "credit" }
    }

    /// El extracto de un mes de una cuenta conectada, en PDF, bajado de Plaid.
    @Model
    public final class BankStatementDocument {
        public var id: UUID = UUID()
        public var companyID: UUID?
        /// Cuenta de los libros y cuenta del banco a las que pertenece.
        public var accountID: UUID?
        public var feedID: UUID?
        /// `statement_id` de Plaid.
        public var plaidStatementID: String = ""
        public var periodStart: Date?
        public var periodEnd: Date = Date()
        public var filename: String = ""
        @Attribute(.externalStorage) public var data: Data?
        public var createdAt: Date = Date()

        public init(plaidStatementID: String, periodEnd: Date, filename: String) {
            self.plaidStatementID = plaidStatementID
            self.periodEnd = periodEnd
            self.filename = filename
        }
    }
}

extension ChirograMigrationPlan {
    /// Ligera: Core Data crea las tablas nuevas, vacías.
    public static var migrateV6toV7: MigrationStage { .lightweight(fromVersion: SchemaV6.self, toVersion: SchemaV7.self) }
}

public typealias BankConnection = SchemaV7.BankConnection
public typealias BankFeed = SchemaV7.BankFeed
public typealias BankStatementDocument = SchemaV7.BankStatementDocument

extension SchemaV7.BankConnection: CompanyOwned {
    public static func ownedBy(_ companyID: UUID, includeOrphans: Bool) -> Predicate<BankConnection> {
        let id: UUID? = companyID
        return #Predicate<BankConnection> { $0.companyID == id || (includeOrphans && $0.companyID == nil) }
    }
}

extension SchemaV7.BankFeed: CompanyOwned {
    public static func ownedBy(_ companyID: UUID, includeOrphans: Bool) -> Predicate<BankFeed> {
        let id: UUID? = companyID
        return #Predicate<BankFeed> { $0.companyID == id || (includeOrphans && $0.companyID == nil) }
    }
}

extension SchemaV7.BankStatementDocument: CompanyOwned {
    public static func ownedBy(_ companyID: UUID, includeOrphans: Bool) -> Predicate<BankStatementDocument> {
        let id: UUID? = companyID
        return #Predicate<BankStatementDocument> { $0.companyID == id || (includeOrphans && $0.companyID == nil) }
    }
}
