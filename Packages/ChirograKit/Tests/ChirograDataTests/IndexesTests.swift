import ChirograCore
import Foundation
import SQLite3
import SwiftData
import Testing
@testable import ChirograData

/// Lee el archivo de un almacén con SQLite directamente (solo lectura): los índices y el plan de una consulta.
enum SQLitePlan {
    static func rows(_ url: URL, _ sql: String) throws -> [String] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path(percentEncoded: false), &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            throw CocoaError(.fileReadUnknown)
        }
        defer { sqlite3_close(db) }
        // Core Data puede tener la base ocupada un momento después de guardar: sin espera, SQLite contesta «database is
        // locked» enseguida (1 de cada 5 veces en `migratesV8Store`).
        sqlite3_busy_timeout(db, 5_000)
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSDebugDescriptionErrorKey: String(cString: sqlite3_errmsg(db))])
        }
        defer { sqlite3_finalize(statement) }
        var rows: [String] = []
        let column = sqlite3_column_count(statement) - 1
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append(sqlite3_column_text(statement, column).map { String(cString: $0) } ?? "")
        }
        return rows
    }

    /// `EXPLAIN QUERY PLAN` en una línea («SEARCH t0 USING INDEX …»).
    static func plan(_ url: URL, _ sql: String) throws -> String {
        try rows(url, "EXPLAIN QUERY PLAN " + sql).joined(separator: " | ")
    }
}

/// Esquema 9 (revisión de rendimiento del 9-dic): las consultas que se repiten al sincronizar con Plaid y en Banca usan
/// los índices en vez de recorrer la tabla (`SCAN`), y la sincronización hace lo mismo que antes leyendo solo la página.
@MainActor
@Suite("Índices del esquema 9 y sincronización con Plaid")
struct IndexesTests {

    /// Las consultas como las escribe Core Data (copiadas de `-com.apple.CoreData.SQLDebug 1`): con la empresa principal,
    /// el filtro de la empresa es `(ZCOMPANYID = ? OR ZCOMPANYID IS NULL)`.
    static let company = "( t0.ZCOMPANYID = ? OR  t0.ZCOMPANYID IS NULL)"
    static let hotQueries: [(name: String, sql: String, index: String)] = [
        ("importar o sincronizar: los que ya están en la cuenta",
         "SELECT t0.Z_PK FROM ZBANKTRANSACTION t0 WHERE (\(company) AND ( t0.ZACCOUNTID = ? AND  t0.ZEXTERNALID IN  (?,?,?) ))",
         "Z_BankTransaction_SwiftDataIndexOnBinaryexternalIDaccountID"),
        ("corregidos y quitados por el banco",
         "SELECT t0.Z_PK FROM ZBANKTRANSACTION t0 WHERE (\(company) AND  t0.ZEXTERNALID IN  (?,?,?) )",
         "Z_BankTransaction_SwiftDataIndexOnBinaryexternalIDaccountID"),
        ("«Por revisar»",
         "SELECT t0.Z_PK FROM ZBANKTRANSACTION t0 WHERE (\(company) AND  t0.ZSTATUSRAW IN  (?,?) ) ORDER BY t0.ZDATE DESC, t0.ZIMPORTEDAT",
         "Z_BankTransaction_SwiftDataIndexOnBinarycompanyIDstatusRawdate"),
        ("repetidos de Plaid de una cuenta",
         "SELECT t0.Z_PK FROM ZBANKTRANSACTION t0 WHERE (\(company) AND ( t0.ZACCOUNTID = ? AND  t0.ZSOURCERAW = ?)) ORDER BY t0.ZIMPORTEDAT, t0.ZID",
         "Z_BankTransaction_SwiftDataIndexOnBinaryaccountIDdate"),
        ("un movimiento por id",
         "SELECT t0.Z_PK FROM ZBANKTRANSACTION t0 WHERE (\(company) AND  t0.ZID = ?) LIMIT 1",
         "Z_BankTransaction_SwiftDataIndexOnBinaryid"),
        ("un asiento por id",
         "SELECT t0.Z_PK FROM ZJOURNALENTRY t0 WHERE (\(company) AND  t0.ZID = ?)",
         "Z_JournalEntry_SwiftDataIndexOnBinaryid"),
        ("los asientos de un documento",
         "SELECT t0.Z_PK FROM ZJOURNALENTRY t0 WHERE (\(company) AND  t0.ZSOURCEDOCUMENTID = ?)",
         "Z_JournalEntry_SwiftDataIndexOnBinarysourceDocumentID"),
        ("los asientos del mes («Más»)",
         "SELECT t0.Z_PK FROM ZJOURNALENTRY t0 WHERE (\(company) AND ( t0.ZDATE >= ? AND  t0.ZDATE <= ?))",
         "Z_JournalEntry_SwiftDataIndexOnBinarycompanyIDdate"),
        ("una cuenta por id",
         "SELECT t0.Z_PK FROM ZACCOUNT t0 WHERE (\(company) AND  t0.ZID = ?) LIMIT 1",
         "Z_Account_SwiftDataIndexOnBinaryid"),
        ("las líneas de la empresa",
         "SELECT t0.Z_PK FROM ZJOURNALLINE t0 WHERE \(company)",
         "Z_JournalLine_SwiftDataIndexOnBinarycompanyID"),
    ]

    @Test("Las consultas que se repiten usan los índices del esquema 9, no recorren la tabla")
    func hotQueriesUseIndexes() throws {
        let url = try MigrationTests.temporaryStore()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        do {
            let container = try ChirograStore.makeContainer(url: url)
            let books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
            _ = try books.setUpCompany(legalName: "Índices LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        }
        for query in Self.hotQueries {
            let plan = try SQLitePlan.plan(url, query.sql)
            #expect(plan.contains(query.index), "\(query.name): \(plan)")
            #expect(!plan.contains("SCAN t0"), "\(query.name): \(plan)")
        }
    }

    /// Por qué el esquema 9 lleva `@Attribute(hashModifier: "9")`: `#Index` no entra en el hash de la entidad. Con solo
    /// `#Index`, Core Data abre el almacén de antes sin migrar y no crea los índices; con el modificador, migra y los crea.
    @Test("Un almacén existente solo gana los índices si el hash de la entidad cambia")
    func indexesNeedHashChange() throws {
        let url = try MigrationTests.temporaryStore()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        // Abrir el contenedor basta: la migración, si la hay, se hace al abrir.
        func open<Plan: SchemaMigrationPlan>(_ schema: any VersionedSchema.Type, _ plan: Plan.Type) throws {
            let full = Schema(versionedSchema: schema)
            _ = try ModelContainer(for: full, migrationPlan: plan,
                                   configurations: ModelConfiguration("Probe", schema: full, url: url, cloudKitDatabase: .none))
        }
        do {
            let schema = Schema(versionedSchema: ProbeV1.self)
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration("Probe", schema: schema, url: url, cloudKitDatabase: .none))
            let context = ModelContext(container)
            context.insert(ProbeV1.Probe())
            try context.save()
        }
        let probeIndexes = { try MigrationTests.indexNames(url).filter { $0.hasPrefix("Z_Probe_") } }
        try open(ProbeV2.self, ProbePlanIndexOnly.self)
        #expect(try probeIndexes().isEmpty)
        try open(ProbeV3.self, ProbePlanWithModifier.self)
        #expect(try probeIndexes() == ["Z_Probe_SwiftDataIndexOnBinarykey"])
    }

    // MARK: Sincronizar con Plaid: lo mismo que antes, leyendo solo la página

    let container: ModelContainer
    let books: Bookkeeper
    let today = Calendar.current.startOfDay(for: Date())

    init() throws {
        container = try ChirograStore.makeContainer(inMemory: true)
        books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Sparkle Cleaning LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
    }

    func account(_ code: String) throws -> Account {
        try #require(try books.accounts().first { $0.code == code })
    }

    /// «AAAA-MM-DD» de hoy más `offset` días.
    func plaidDate(_ offset: Int) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Calendar.current.date(byAdding: .day, value: offset, to: today)!)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    func line(_ i: Int, _ id: String) -> BankStatementLine {
        BankStatementLine(date: Calendar.current.date(byAdding: .day, value: -(i % 300), to: today)!, amount: Int64(-100 - i),
                          details: "Movimiento \(i)", externalID: id)
    }

    @Test("Importar más de una tanda de 500: no repite lo que ya estaba en la cuenta, sí lo de otra cuenta")
    func importInBatches() throws {
        let checking = try account("1010")
        let first = (0..<1_200).map { line($0, "e-\($0)") }
        #expect(try books.importStatementLines(first, source: .plaid, into: checking, applyRules: false).imported.count == 1_200)
        // Lo mismo y 300 nuevos (dos de ellos repetidos en la propia página): 1.200 repetidos + 1 de la página.
        let second = first + (1_200..<1_500).map { line($0, "e-\($0)") } + [line(1_300, "e-1300")]
        let again = try books.importStatementLines(second, source: .plaid, into: checking, applyRules: false)
        #expect(again.imported.count == 300)
        #expect(again.duplicates == 1_201)
        #expect(try books.bankTransactions(account: checking).count == 1_500)
        // En otra cuenta, los mismos `externalID` sí entran (el repetido es por cuenta).
        let card = try #require(try books.accounts().first { $0.subtype == .creditCard })
        #expect(try books.importStatementLines(Array(first.prefix(10)), source: .plaid, into: card, applyRules: false).imported.count == 10)
    }

    @Test("Corregidos y quitados en una página grande: solo los de la cuenta y por revisar")
    func modifiedAndRemovedPage() throws {
        let connection = try books.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-1", institution: "First Platypus Bank"),
            accounts: [PlaidAccount(id: "a-che", name: "Plaid Checking", mask: "0000", type: "depository", subtype: "checking", current: 0)]),
            now: today)
        let checking = try account("1010")
        let feed = try #require(try books.bankFeeds().first)
        try books.setBankFeed(feed, account: checking, importFrom: Calendar.current.date(byAdding: .year, value: -1, to: today)!)
        let added = (0..<700).map { PlaidTransaction(id: "p-\($0)", accountID: "a-che", date: plaidDate(-8), amount: -10, name: "Café \($0)") }
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: added), to: connection, now: today)
        // Uno ya registrado y uno de un archivo con el mismo id en la misma cuenta: no se tocan.
        let registered = try #require(try books.bankInbox(account: checking).first { $0.externalID == "p-3" })
        try books.categorize(registered, as: account("6100"))
        let fromFile = BankTransaction(accountID: checking.id, date: today, amount: -10, details: "Del CSV", externalID: "p-5", source: .csv)
        books.insert(fromFile)
        try books.context.save()

        let modified = (0..<600).map { PlaidTransaction(id: "p-\($0)", accountID: "a-che", date: plaidDate(-7), amount: -20, name: "Café \($0)") }
        let removed = (600..<700).map { "p-\($0)" } + ["p-5", "no-esta"]
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t2", modified: modified, removed: removed), to: connection, now: today)
        // 600 corregidos menos el registrado, más el del archivo con el mismo id (corregir no mira el origen, como antes).
        #expect(summary.updated == 600)
        // 100 quitados y el p-5 de Plaid; el del archivo se queda.
        #expect(summary.removed == 101)
        let left = try books.bankTransactions(account: checking)
        #expect(left.count == 700 - 101 + 1)
        #expect(left.first { $0.id == registered.id }?.amount == -10)
        #expect(left.contains { $0.id == fromFile.id })
        #expect(left.filter { $0.source == .plaid && $0.status == .toReview }.allSatisfy { $0.amount == -20 })
    }

    @Test("Los repetidos se quitan solo en las cuentas que se piden; sin cuentas, en todas")
    func duplicatesOnlyInTouchedAccounts() throws {
        let checking = try account("1010")
        let card = try #require(try books.accounts().first { $0.subtype == .creditCard })
        for account in [checking, card] {
            for copy in 0..<2 {
                let bank = BankTransaction(accountID: account.id, date: today, amount: -100, details: "Repetido", externalID: "dup", source: .plaid)
                bank.importedAt = today.addingTimeInterval(Double(copy))
                books.insert(bank)
            }
        }
        try books.context.save()
        let reviewed = try #require(try books.bankTransactions(account: checking).max { $0.importedAt < $1.importedAt })
        try books.categorize(reviewed, as: account("6100"))
        #expect(try books.removeDuplicatePlaidTransactions(accounts: [checking.id]) == 1)
        #expect(try books.bankTransactions(account: checking).map(\.id) == [reviewed.id])
        #expect(try books.bankTransactions(account: card).count == 2)
        #expect(try books.removeDuplicatePlaidTransactions(accounts: []) == 0)
        // Dos por revisar: se queda el más antiguo, como sin cuentas.
        let oldest = try #require(try books.bankTransactions(account: card).min { $0.importedAt < $1.importedAt })
        #expect(try books.removeDuplicatePlaidTransactions(accounts: [card.id]) == 1)
        #expect(try books.bankTransactions(account: card).map(\.id) == [oldest.id])
        #expect(try books.removeDuplicatePlaidTransactions() == 0)
    }
}

// Un modelo de prueba en tres versiones: sin índice, con `#Index` y con `#Index` más el modificador del hash.
private enum ProbeV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [Probe.self] }
    @Model final class Probe {
        var key: String = "a"
        init() {}
    }
}

private enum ProbeV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static var models: [any PersistentModel.Type] { [Probe.self] }
    @Model final class Probe {
        #Index<Probe>([\.key])
        var key: String = "a"
        init() {}
    }
}

private enum ProbeV3: VersionedSchema {
    static let versionIdentifier = Schema.Version(3, 0, 0)
    static var models: [any PersistentModel.Type] { [Probe.self] }
    @Model final class Probe {
        #Index<Probe>([\.key])
        @Attribute(hashModifier: "9") var key: String = "a"
        init() {}
    }
}

private enum ProbePlanIndexOnly: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [ProbeV1.self, ProbeV2.self] }
    static var stages: [MigrationStage] { [.lightweight(fromVersion: ProbeV1.self, toVersion: ProbeV2.self)] }
}

/// De la 1 a la 3 sin pasar por la 2: con las dos en el plan, Core Data se niega («Duplicate version checksums across
/// stages detected»), porque la 1 y la 2 tienen el mismo hash. Otra razón para el modificador del esquema 9.
private enum ProbePlanWithModifier: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [ProbeV1.self, ProbeV3.self] }
    static var stages: [MigrationStage] { [.lightweight(fromVersion: ProbeV1.self, toVersion: ProbeV3.self)] }
}
