import ChirograCore
import Foundation
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import ChirograData

/// Escribe la base de una versión publicada con el código de esa versión (revisión externa del 10-dic, 3.ª captura:
/// «pruebas de migración con bases representativas de versiones publicadas»). No es de la app ni de sus pruebas:
/// `scripts/bases-publicadas.sh` lo copia en las pruebas del paquete de cada versión publicada (sacada de git) y lo corre
/// con `CHIROGRA_GENERAR=<carpeta>`. La base y su `manifiesto.json` (lo que esa versión cuenta y suma) van a
/// `Packages/ChirograKit/Tests/BasesPublicadas/`; `PublishedStoresTests` las migra con el código de hoy y compara.
///
/// Los libros: los datos de ejemplo de esa versión (los mismos del revisor de Apple: facturas, cobros, gastos, cuentas por
/// pagar, estimados, banco, presupuesto, agenda… según la versión), un recibo grande en PDF (va al almacenamiento externo) y un
/// cierre de libros. Todo inventado; el aparato se llama «Mac de pruebas».
@MainActor
@Suite("Generar la base de una versión publicada")
struct GenerarBasePublicada {
    nonisolated static var carpeta: String? { ProcessInfo.processInfo.environment["CHIROGRA_GENERAR"] }

    @Test("Generar", .enabled(if: carpeta != nil))
    func generar() throws {
        let carpeta = URL(filePath: try #require(Self.carpeta), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        #if CON_APARATO
        Bookkeeper.deviceNameOverride = "Mac de pruebas"
        #endif
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let today = calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 12))!
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }

        do {
            let container = try ChirograStore.makeContainer(url: carpeta.appending(path: "Chirogra.store"))
            let context = container.mainContext
            try SampleData.populate(context, today: today, calendar: calendar, locale: Locale(identifier: "es_US"))
            let books = Bookkeeper(context: context, actor: "Pruebas")
            let gastos = try context.fetch(FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.date)]))
            let gasto = try #require(gastos.first { $0.payee == "Home Depot" } ?? gastos.first)
            // En PDF: se guarda tal cual (una foto se vuelve a comprimir y estos bytes no son una imagen).
            let recibo = Data("%PDF-1.4\n".utf8) + Data(repeating: 7, count: 300_000)
            _ = try books.attachReceipt(recibo, filename: "recibo.pdf", contentType: .pdf, to: gasto)
            try books.closeBooks(through: day(-90), note: "Cierre de prueba", device: "Mac de pruebas", calendar: calendar)
            try context.save()
        }

        // El manifiesto, con un contenedor nuevo: lo que quedó en disco.
        let container = try ChirograStore.makeContainer(url: carpeta.appending(path: "Chirogra.store"))
        let context = container.mainContext
        func contar<T: PersistentModel>(_ tipo: T.Type) throws -> Int { try context.fetchCount(FetchDescriptor<T>()) }
        var conteos: [String: Int] = [:]
        for modelo in try #require(ChirograMigrationPlan.schemas.last).models {
            conteos[String(describing: modelo)] = try contar(modelo)
        }
        var saldos: [String: Int64] = [:]
        for linea in try context.fetch(FetchDescriptor<JournalLine>()) {
            saldos[linea.account?.code ?? "?", default: 0] += linea.debit - linea.credit
        }
        var facturas: [String: [String: Int64]] = [:]
        for factura in try context.fetch(FetchDescriptor<Invoice>()) {
            facturas[factura.number] = ["total": factura.total, "pendiente": factura.balanceDue]
        }
        let empresa = try #require(try Bookkeeper(context: context).company())
        let adjuntos = try context.fetch(FetchDescriptor<ChirograData.Attachment>()).map { $0.data?.count ?? 0 }
        let esquema = try #require(ChirograMigrationPlan.schemas.last).versionIdentifier
        let cierre = try #require(empresa.lockDate)
        let manifiesto: [String: Any] = [
            "esquema": "\(esquema)",
            "conteos": conteos,
            "saldos": saldos,
            "facturas": facturas,
            "empresa": empresa.legalName,
            "cierre": ISO8601DateFormatter().string(from: cierre),
            "adjuntos": adjuntos,
        ]
        let datos = try JSONSerialization.data(withJSONObject: manifiesto, options: [.prettyPrinted, .sortedKeys])
        try datos.write(to: carpeta.appending(path: "manifiesto.json"))
    }
}
