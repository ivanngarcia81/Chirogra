import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// Las bases de las versiones publicadas en la App Store (revisión externa del 10-dic, 3.ª captura: «automatizar
/// pruebas de migración con bases representativas de versiones publicadas»). Cada una la escribió el código de esa
/// versión, sacado de git (`scripts/bases-publicadas.sh`): sus datos de ejemplo (los del revisor de Apple), un recibo
/// grande en el almacenamiento externo y un cierre de libros. Su `manifiesto.json` es lo que esa versión contaba y
/// sumaba. Aquí se abre una copia con el contenedor de hoy (migra hasta el esquema actual) y:
/// - nada se pierde ni cambia: cuántos hay de cada modelo, el saldo de cada cuenta, cada factura, la empresa, el cierre y
///   los bytes del recibo;
/// - los libros siguen bien con el código de hoy: todo con empresa, las balanzas cuadran (devengo y caja), los saldos
///   guardados cuadran con sus registros, los avisos se calculan y están los índices del esquema 9;
/// - se puede seguir trabajando: la siguiente factura toma el número que sigue, lo cerrado sigue cerrado, y al volver a
///   abrir no se migra otra vez ni se pierde nada.
/// Las versiones 1.1 y 1.2 no llegaron a la tienda (solo TestFlight); sus esquemas (4 y 5) los prueban `MigrationTests`
/// y la 1.3, que usa el 5.
@MainActor
@Suite("Migración de las bases de las versiones publicadas")
struct PublishedStoresTests {

    /// Versión y build de la App Store de cada base (la carpeta en `Tests/BasesPublicadas`).
    nonisolated static let versions = ["1.0.1-15", "1.3.0-64", "1.4.0-74"]

    nonisolated static let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "BasesPublicadas", directoryHint: .isDirectory)

    struct Manifest: Decodable {
        let esquema: String
        let conteos: [String: Int]
        let saldos: [String: Int64]
        let facturas: [String: [String: Int64]]
        let empresa: String
        let cierre: Date
        let adjuntos: [Int]
    }

    static func manifest(_ version: String) throws -> Manifest {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Manifest.self, from: Data(contentsOf: folder.appending(path: "\(version)/manifiesto.json")))
    }

    /// Una copia de la base de `version` (el almacén y su almacenamiento externo) en una carpeta temporal.
    static func copy(_ version: String) throws -> URL {
        let destination = FileManager.default.temporaryDirectory.appending(path: "chirogra-publicada-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.copyItem(at: folder.appending(path: version, directoryHint: .isDirectory), to: destination)
        return destination.appending(path: "Chirogra.store")
    }

    /// Cuántos hay de cada modelo del esquema actual, por nombre.
    static func counts(_ context: ModelContext) throws -> [String: Int] {
        func count<T: PersistentModel>(_ type: T.Type) throws -> Int { try context.fetchCount(FetchDescriptor<T>()) }
        var counts: [String: Int] = [:]
        for model in try #require(ChirograMigrationPlan.schemas.last).models {
            counts[String(describing: model)] = try count(model)
        }
        return counts
    }

    /// Debe menos haber de cada cuenta, por código (como el manifiesto).
    static func balances(_ context: ModelContext) throws -> [String: Int64] {
        var balances: [String: Int64] = [:]
        for line in try context.fetch(FetchDescriptor<JournalLine>()) {
            balances[line.account?.code ?? "?", default: 0] += line.debit - line.credit
        }
        return balances
    }

    @Test("Están todas las bases de la carpeta y cada una se escribió con el esquema de su versión")
    func folderMatchesVersions() throws {
        let folders = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path(percentEncoded: false)).filter { !$0.hasPrefix(".") }
        #expect(folders.sorted() == Self.versions)
        #expect(try Self.versions.map { try Self.manifest($0).esquema } == ["3.0.0", "5.0.0", "6.0.0"])
    }

    @Test("La base de una versión publicada se migra sin perder nada y los libros siguen bien", arguments: versions)
    func migrates(version: String) throws {
        let manifest = try Self.manifest(version)
        let url = try Self.copy(version)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let lockDate: Date
        do {
            let container = try ChirograStore.makeContainer(url: url)
            let context = container.mainContext
            let books = Bookkeeper(context: context, actor: "Pruebas")

            // Lo de esa versión, igual.
            let counts = try Self.counts(context)
            for (entity, count) in manifest.conteos.sorted(by: { $0.key < $1.key }) {
                #expect(counts[entity] == count, "\(version): \(entity)")
            }
            #expect(try Self.balances(context) == manifest.saldos)
            for invoice in try context.fetch(FetchDescriptor<Invoice>()) {
                #expect(manifest.facturas[invoice.number] == ["total": invoice.total, "pendiente": invoice.balanceDue], "\(version): \(invoice.number)")
            }
            let company = try #require(try books.company())
            #expect(company.legalName == manifest.empresa)
            lockDate = try #require(company.lockDate)
            #expect(lockDate == manifest.cierre)
            #expect(try context.fetch(FetchDescriptor<ChirograData.Attachment>()).map { $0.data?.count ?? 0 }.sorted() == manifest.adjuntos.sorted())

            // Los libros, bien con el código de hoy.
            #expect(try MigrationTests.orphanCount(context) == 0)
            #expect(try context.fetch(FetchDescriptor<Company>()).filter { !$0.isArchived }.count == 1)
            #expect(ReportBuilder.trialBalance(accounts: try books.ledgerAccounts(), lines: try books.ledgerLines(), asOf: .distantFuture).isBalanced)
            #expect(try books.trialBalance(asOf: .distantFuture, basis: .cash).isBalanced)
            #expect(try books.reconcileDocumentBalances(confirming: []).discrepancies.isEmpty)
            _ = try books.notices()

            // Se sigue trabajando: la factura que sigue y lo cerrado, cerrado.
            let customer = try #require(try context.fetch(FetchDescriptor<Customer>(sortBy: [SortDescriptor(\.name)])).first)
            let services = try #require(try books.accounts().first { $0.code == "4000" })
            let invoice = Invoice(customer: customer, issueDate: Date())
            books.insert(invoice)
            let line = InvoiceLine(details: "Después de actualizar", unitPrice: 50_000, isTaxable: false, incomeAccountID: services.id)
            line.invoice = invoice
            books.insert(line)
            _ = try books.issue(invoice)
            let last = try #require(manifest.facturas.keys.compactMap { Int($0.drop { !$0.isNumber }) }.max())
            #expect(invoice.number == "F-\(last + 1)")
            #expect(invoice.balanceDue == 50_000)
            let checking = try #require(try books.accounts().first { $0.code == "1010" })
            let closed = Calendar.current.date(byAdding: .day, value: -1, to: lockDate) ?? lockDate
            #expect(throws: (any Error).self) {
                try books.post(JournalEntryDraft(date: closed, memo: "En lo cerrado", lines: [.debit(checking.id, 100), .credit(services.id, 100)]))
            }
            try context.save()
        }

        // Al volver a abrir: no se migra otra vez ni se pierde nada, y están los índices del esquema 9.
        let reopened = try ChirograStore.makeContainer(url: url)
        let counts = try Self.counts(reopened.mainContext)
        #expect(counts["Invoice"] == (manifest.conteos["Invoice"] ?? 0) + 1)
        #expect(counts["Account"] == manifest.conteos["Account"])
        #expect(try Bookkeeper(context: reopened.mainContext).company()?.lockDate == lockDate)
        let indexes = try MigrationTests.indexNames(url)
        for name in ["Z_JournalEntry_SwiftDataIndexOnBinarycompanyIDdate", "Z_JournalLine_SwiftDataIndexOnBinarycompanyID",
                     "Z_BankTransaction_SwiftDataIndexOnBinaryaccountIDdate", "Z_Account_SwiftDataIndexOnBinaryid"] {
            #expect(indexes.contains(name), "\(version): falta \(name)")
        }
    }
}
