import ChirograCore
import Foundation
import SwiftData

// Esquema 8.0.0 (6-dic-2026, versión 1.5; docs/DATOS-V8.md). Los logos de los comercios: `BankTransaction` gana dos
// propiedades de texto con valor por defecto (CloudKit lo admite y la migración es ligera), lo que Plaid da de cada
// movimiento además del comercio:
// - `merchantLogoURL`: la dirección del logo del comercio (PNG de 100×100 en los servidores de Plaid);
// - `merchantCategory`: la categoría de Plaid (`personal_finance_category.primary`: `FOOD_AND_DRINK`…), para el icono
//   de los que no traen logo.
// Los importados de un archivo y los que llegaron antes de este esquema las tienen vacías.
//
// Los demás modelos son los del 7, sin cambios: este esquema los reutiliza (como el 5 los del 4). `BankTransaction` no
// tiene relaciones, así que ningún otro modelo cambia de clase. Su versión de `SchemaV5` queda congelada
// (`FrozenSchemaTests`).

public enum SchemaV8: VersionedSchema {
    public static let versionIdentifier = Schema.Version(8, 0, 0)

    public static var models: [any PersistentModel.Type] {
        SchemaV7.models.map { model in
            ObjectIdentifier(model) == ObjectIdentifier(SchemaV5.BankTransaction.self) ? BankTransaction.self : model
        }
    }

    /// Movimiento de un extracto bancario o de tarjeta, venga de donde venga (`BankTransactionSource`: CSV, OFX/QFX o
    /// Plaid). Nace «por revisar» y termina emparejado con una línea del diario, categorizado (se creó un gasto, cobro o
    /// transferencia desde él) o ignorado.
    ///
    /// **Signo de `amount`:** el efecto en la cuenta contable vista como debe − haber. En un banco, positivo = depósito
    /// y negativo = cargo; en una tarjeta, negativo = compra (aumenta la deuda) y positivo = pago o devolución.
    @Model
    public final class BankTransaction {
        public var id: UUID = UUID()
        public var companyID: UUID?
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
    /// Ligera: Core Data añade `merchantLogoURL` y `merchantCategory` con su valor por defecto (cadena vacía).
    public static var migrateV7toV8: MigrationStage { .lightweight(fromVersion: SchemaV7.self, toVersion: SchemaV8.self) }
}

extension SchemaV8.BankTransaction: CompanyOwned {
    public static func ownedBy(_ companyID: UUID, includeOrphans: Bool) -> Predicate<SchemaV8.BankTransaction> {
        let id: UUID? = companyID
        return #Predicate<SchemaV8.BankTransaction> { $0.companyID == id || (includeOrphans && $0.companyID == nil) }
    }
}
