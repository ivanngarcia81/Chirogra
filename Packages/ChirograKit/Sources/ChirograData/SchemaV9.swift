import ChirograCore
import Foundation
import SwiftData

// Esquema 9.0.0 (9-dic-2026, revisión de rendimiento). **Solo índices de SQLite**: ninguna propiedad, relación ni modelo
// nuevo. Hasta el 8 ningún modelo declaraba `#Index` y SQLite solo tenía los índices de las relaciones, así que buscar
// por `companyID`, `accountID`, `externalID`, `id` o la fecha recorría la tabla entera (`EXPLAIN QUERY PLAN` decía
// `SCAN`): sincronizar con Plaid congelaba la app leyendo la cuenta entera.
//
// Cambian cuatro modelos, copiados tal cual con su `#Index`: los movimientos del banco (los del 8) y el plan de cuentas,
// los asientos y sus líneas (los del 4; las tres clases se relacionan solo entre sí, así que ninguna otra cambia).
//
// **Por qué `@Attribute(hashModifier: "9")` en `companyID`:** los índices no entran en el hash de versión de la entidad
// (lo comprueba `FrozenSchemaTests`), así que con solo `#Index` Core Data ve el almacén del 8 como compatible, lo abre sin
// migrar y los índices solo existirían en los almacenes nuevos. El modificador cambia el hash, la migración ligera
// rehace las tablas y crea los índices. Un esquema posterior que copie estas clases tiene que conservarlo.
//
// **CloudKit:** los índices y el modificador del hash son solo del almacén local. Los tipos de registro de CloudKit
// (`CD_<entidad>` con un campo `CD_<propiedad>` por atributo y relación) no cambian: mismos nombres, tipos, opcionales y
// valores por defecto que en el 8 (`CloudKitSchemaTests.schema9SameCloudKitRecords`). No hay que desplegar el esquema de
// CloudKit.

public enum SchemaV9: VersionedSchema {
    public static let versionIdentifier = Schema.Version(9, 0, 0)

    /// Las clases del 8 que este esquema sustituye por las suyas (con índices).
    static let replaced: [ObjectIdentifier: any PersistentModel.Type] = [
        ObjectIdentifier(SchemaV4.Account.self): Account.self,
        ObjectIdentifier(SchemaV4.JournalEntry.self): JournalEntry.self,
        ObjectIdentifier(SchemaV4.JournalLine.self): JournalLine.self,
        ObjectIdentifier(SchemaV8.BankTransaction.self): BankTransaction.self,
    ]

    public static var models: [any PersistentModel.Type] {
        SchemaV8.models.map { replaced[ObjectIdentifier($0)] ?? $0 }
    }

    // MARK: Plan de cuentas, asientos y líneas (los del 4, con índices)
    //
    // `id` (las búsquedas sueltas: `account(id:)`, el asiento de un documento…) y la empresa en los tres; en los asientos,
    // la empresa con la fecha (los de un mes) y el documento que los generó (`sourceDocumentID`).

    @Model
    public final class Account {
        #Index<Account>([\.id], [\.companyID])
        public var id: UUID = UUID()
        /// Esquema 4: empresa a la que pertenece (`Company.id`). `nil` = registro huérfano (de antes de la migración o de
        /// un aparato con una versión anterior): cuenta como de la empresa principal (`Bookkeeper+Companies.swift`).
        @Attribute(hashModifier: "9") public var companyID: UUID?
        public var code: String = ""
        public var name: String = ""
        public var subtypeRaw: String = AccountSubtype.otherAsset.rawValue
        public var details: String = ""
        /// Cuentas de sistema (CxC, CxP, Sales Tax Payable…): no se borran ni cambian de tipo.
        public var isSystem: Bool = false
        public var isArchived: Bool = false
        public var createdAt: Date = Date()
        /// Esquema 2: últimos 4 dígitos de la cuenta bancaria o tarjeta, para mostrar «Corriente ••4821». Vacío = sin dígitos.
        public var last4: String = ""
        /// Esquema 4: línea del formulario de impuestos (`TaxFormLine.id`, p. ej. «scheduleC:22»), `TaxFormCatalog.none`
        /// para excluirla, o vacío = la sugerida por el código de la cuenta (`TaxFormCatalog.defaultLine`).
        public var taxFormLineRaw: String = ""

        public var parent: Account?
        @Relationship(deleteRule: .nullify, inverse: \Account.parent)
        public var children: [Account]? = []
        @Relationship(deleteRule: .nullify, inverse: \JournalLine.account)
        public var lines: [JournalLine]? = []

        public init(code: String, name: String, subtype: AccountSubtype, isSystem: Bool = false, parent: Account? = nil) {
            self.code = code
            self.name = name
            self.subtypeRaw = subtype.rawValue
            self.isSystem = isSystem
            self.parent = parent
        }

        public var subtype: AccountSubtype {
            get { AccountSubtype(rawValue: subtypeRaw) ?? .otherAsset }
            set { subtypeRaw = newValue.rawValue }
        }

        public var type: AccountType { subtype.accountType }
        public var isLeaf: Bool { (children ?? []).isEmpty }
        public var isPostable: Bool { !isArchived && isLeaf }
        public var displayName: String { code.isEmpty ? name : "\(code) · \(name)" }

        /// «Corriente ••4821» si hay últimos 4 dígitos; si no, el nombre.
        public var maskedName: String { last4.isEmpty ? name : "\(name) ••\(last4)" }

        public var ledgerAccount: LedgerAccount {
            LedgerAccount(id: id, code: code, name: name, subtype: subtype)
        }

        public var accountInfo: AccountInfo {
            AccountInfo(id: id, type: type, isPostable: isPostable)
        }
    }

    @Model
    public final class JournalEntry {
        #Index<JournalEntry>([\.id], [\.companyID, \.date], [\.sourceDocumentID])
        public var id: UUID = UUID()
        /// Esquema 4: empresa a la que pertenece (`Company.id`). `nil` = registro huérfano (de antes de la migración o de
        /// un aparato con una versión anterior): cuenta como de la empresa principal (`Bookkeeper+Companies.swift`).
        @Attribute(hashModifier: "9") public var companyID: UUID?
        public var number: Int = 0
        public var date: Date = Date()
        public var memo: String = ""
        public var statusRaw: String = EntryStatus.posted.rawValue
        public var sourceRaw: String = EntrySource.manual.rawValue
        /// Documento que generó el asiento (factura, pago, gasto…), si lo hay.
        public var sourceDocumentID: UUID?
        /// Asiento al que este revierte / asiento que revirtió a este.
        public var reversesEntryID: UUID?
        public var reversedByEntryID: UUID?
        public var createdAt: Date = Date()
        /// Esquema 2: al editar un documento contabilizado (p. ej. un gasto), el asiento nuevo apunta al que sustituye
        /// y el original, ya revertido, al que lo sustituyó.
        public var replacesEntryID: UUID?
        public var replacedByEntryID: UUID?

        @Relationship(deleteRule: .cascade, inverse: \JournalLine.entry)
        public var lines: [JournalLine]? = []

        public init(number: Int, date: Date, memo: String, source: EntrySource, status: EntryStatus = .posted) {
            self.number = number
            self.date = date
            self.memo = memo
            self.sourceRaw = source.rawValue
            self.statusRaw = status.rawValue
        }

        public var status: EntryStatus { EntryStatus(rawValue: statusRaw) ?? .draft }
        public var source: EntrySource { EntrySource(rawValue: sourceRaw) ?? .manual }
        public var isReversed: Bool { reversedByEntryID != nil }
        public var sortedLines: [JournalLine] { (lines ?? []).sorted { $0.order < $1.order } }
        public var totalDebits: Int64 { (lines ?? []).reduce(0) { $0.saturatingAdding($1.debit) } }
        public var totalCredits: Int64 { (lines ?? []).reduce(0) { $0.saturatingAdding($1.credit) } }

        public var draft: JournalEntryDraft {
            JournalEntryDraft(date: date, memo: memo, source: source, lines: sortedLines.compactMap { line in
                guard let accountID = line.account?.id else { return nil }
                return JournalLineDraft(accountID: accountID, debit: line.debit, credit: line.credit, memo: line.memo)
            })
        }
    }

    @Model
    public final class JournalLine {
        #Index<JournalLine>([\.id], [\.companyID])
        public var id: UUID = UUID()
        /// Esquema 4: empresa a la que pertenece (`Company.id`). `nil` = registro huérfano (de antes de la migración o de
        /// un aparato con una versión anterior): cuenta como de la empresa principal (`Bookkeeper+Companies.swift`).
        @Attribute(hashModifier: "9") public var companyID: UUID?
        public var debit: Int64 = 0
        public var credit: Int64 = 0
        public var memo: String = ""
        public var order: Int = 0
        public var customerID: UUID?
        public var vendorID: UUID?
        /// Esquema 4: conciliación en la que se marcó la línea (`Reconciliation.id`) y cuándo. Las líneas de una
        /// conciliación terminada no se revierten sin `Bookkeeper.allowingReconciledChanges()`.
        public var reconciliationID: UUID?
        public var clearedAt: Date?

        public var entry: JournalEntry?
        public var account: Account?

        public init(account: Account, debit: Int64, credit: Int64, memo: String = "", order: Int) {
            self.account = account
            self.debit = debit
            self.credit = credit
            self.memo = memo
            self.order = order
        }
    }

    // MARK: Movimientos del banco (los del 8, con índices)

    /// Movimiento de un extracto bancario o de tarjeta (`SchemaV8.BankTransaction`, donde está explicado el signo de
    /// `amount`). Índices: `externalID` con la cuenta (no importar dos veces lo mismo; corregidos y quitados de Plaid),
    /// cuenta y fecha (los movimientos de una cuenta, el último importado), empresa, estado y fecha («Por revisar» y su
    /// recuento por empresa) y `matchedLineID`. Sin estadísticas de SQLite (Core Data no ejecuta `ANALYZE`), SQLite elige
    /// el índice que fija más columnas: por eso `externalID` va con la cuenta y el estado con la empresa delante.
    @Model
    public final class BankTransaction {
        #Index<BankTransaction>([\.id], [\.externalID, \.accountID], [\.accountID, \.date], [\.companyID, \.statusRaw, \.date], [\.matchedLineID])
        public var id: UUID = UUID()
        @Attribute(hashModifier: "9") public var companyID: UUID?
        /// Cuenta contable de banco o tarjeta a la que pertenece el extracto.
        public var accountID: UUID?
        public var date: Date = Date()
        public var amount: Int64 = 0
        /// Descripción tal como viene del banco («UBER *TRIP HELP.UBER.COM»).
        public var details: String = ""
        /// Beneficiario o pagador, si el extracto lo separa (OFX `NAME`), si Plaid reconoce el comercio o si una regla
        /// lo puso.
        public var payee: String = ""
        public var memo: String = ""
        public var checkNumber: String = ""
        /// Identificador del banco (OFX `FITID`, `transaction_id` de Plaid) o, si el CSV no trae uno, un hash estable de
        /// fecha, importe y descripción (`BankStatementLine.stableID`). Con él no se importa dos veces lo mismo.
        public var externalID: String = ""
        public var sourceRaw: String = BankSourceKind.csv.rawValue
        public var statusRaw: String = BankTransactionStatus.toReview.rawValue
        /// Cuenta (de gasto, ingreso…) propuesta por una regla o elegida por el usuario para categorizarlo. En uno
        /// dividido, la de la parte mayor (las partes son las líneas del documento creado).
        public var categoryAccountID: UUID?
        public var vendorID: UUID?
        public var customerID: UUID?
        /// Regla que lo categorizó, si alguna.
        public var ruleID: UUID?
        /// Asiento y línea del diario con que quedó emparejado (la línea es la de `accountID`).
        public var matchedEntryID: UUID?
        public var matchedLineID: UUID?
        /// Documento creado desde el movimiento (gasto, cobro, asiento de transferencia).
        public var createdDocumentID: UUID?
        /// Importación en la que llegó (todas las líneas de un archivo comparten el mismo).
        public var importBatchID: UUID?
        public var importedAt: Date = Date()
        public var reviewedAt: Date?
        /// Esquema 5: por qué se excluyó («Duplicado», «Personal»…). Vacío si no se excluyó o no se dio motivo.
        public var ignoreReason: String = ""
        /// Esquema 8: dirección `https` del logo del comercio que da Plaid (PNG de 100×100). Vacía si no hay.
        public var merchantLogoURL: String = ""
        /// Esquema 8: categoría de Plaid (`personal_finance_category.primary`: `FOOD_AND_DRINK`, `TRANSFER_OUT`…).
        /// Vacía si no hay.
        public var merchantCategory: String = ""

        public init(accountID: UUID?, date: Date, amount: Int64, details: String, externalID: String, source: BankSourceKind) {
            self.accountID = accountID
            self.date = date
            self.amount = amount
            self.details = details
            self.externalID = externalID
            self.sourceRaw = source.rawValue
        }

        public var status: BankTransactionStatus {
            get { BankTransactionStatus(rawValue: statusRaw) ?? .toReview }
            set { statusRaw = newValue.rawValue }
        }

        public var source: BankSourceKind { BankSourceKind(rawValue: sourceRaw) ?? .csv }
        /// Entra dinero (depósito, o pago/devolución en una tarjeta).
        public var isInflow: Bool { amount > 0 }
        public var isPending: Bool { status == .toReview }
    }
}

extension ChirograMigrationPlan {
    /// Ligera: Core Data rehace las tablas de los cuatro modelos con sus índices; los datos no cambian.
    public static var migrateV8toV9: MigrationStage { .lightweight(fromVersion: SchemaV8.self, toVersion: SchemaV9.self) }
}

extension SchemaV9.Account: CompanyOwned {
    public static func ownedBy(_ companyID: UUID, includeOrphans: Bool) -> Predicate<SchemaV9.Account> {
        let id: UUID? = companyID
        return #Predicate<SchemaV9.Account> { $0.companyID == id || (includeOrphans && $0.companyID == nil) }
    }
}

extension SchemaV9.JournalEntry: CompanyOwned {
    public static func ownedBy(_ companyID: UUID, includeOrphans: Bool) -> Predicate<SchemaV9.JournalEntry> {
        let id: UUID? = companyID
        return #Predicate<SchemaV9.JournalEntry> { $0.companyID == id || (includeOrphans && $0.companyID == nil) }
    }
}

extension SchemaV9.JournalLine: CompanyOwned {
    public static func ownedBy(_ companyID: UUID, includeOrphans: Bool) -> Predicate<SchemaV9.JournalLine> {
        let id: UUID? = companyID
        return #Predicate<SchemaV9.JournalLine> { $0.companyID == id || (includeOrphans && $0.companyID == nil) }
    }
}

extension SchemaV9.BankTransaction: CompanyOwned {
    public static func ownedBy(_ companyID: UUID, includeOrphans: Bool) -> Predicate<SchemaV9.BankTransaction> {
        let id: UUID? = companyID
        return #Predicate<SchemaV9.BankTransaction> { $0.companyID == id || (includeOrphans && $0.companyID == nil) }
    }
}
