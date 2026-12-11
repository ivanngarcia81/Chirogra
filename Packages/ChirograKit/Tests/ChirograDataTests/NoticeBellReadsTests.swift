import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// Revisión externa (3), punto 6: la campana de Inicio calcula los avisos en cada dibujo y, con un diario grande,
/// tardaba ~1,7 s. Ahora el diario se lee con sus líneas en una sola consulta (antes, una por asiento) y el aviso del
/// pago al IRS solo lo lee en los 15 días antes de que venza. Los avisos son los mismos que antes, todos los días del año.
@MainActor
@Suite("Campana de Inicio: el diario, solo cuando hace falta")
struct NoticeBellReadsTests {
    let container: ModelContainer
    let books: Bookkeeper
    let calendar = Calendar.current

    func day(_ month: Int, _ day: Int, year: Int = 2026) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }

    init() throws {
        container = try ChirograStore.makeContainer(inMemory: true)
        let context = container.mainContext
        books = Bookkeeper(context: context, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Campana LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        let accounts = try books.accounts()
        let checking = try #require(accounts.first { $0.code == "1010" })
        let income = try #require(accounts.first { $0.type == .income && $0.isPostable })
        let supplies = try #require(accounts.first { $0.code == "6500" })
        // 240 asientos del 1-ene-2025 al 31-dic-2026 (un cobro y dos gastos de cada tres), guardados de una vez.
        let companyID = try books.resolvedCompanyID()
        let start = try day(1, 1, year: 2025)
        for i in 0..<240 {
            let date = try #require(calendar.date(byAdding: .day, value: i * 3, to: start))
            let entry = JournalEntry(number: i + 1, date: date, memo: "Asiento \(i)", source: .manual)
            let isSale = i % 3 == 0
            let amount: Int64 = isSale ? 90_000 : 10_000
            let lines = [JournalLine(account: checking, debit: isSale ? amount : 0, credit: isSale ? 0 : amount, order: 0),
                         JournalLine(account: isSale ? income : supplies, debit: isSale ? 0 : amount, credit: isSale ? amount : 0, order: 1)]
            entry.companyID = companyID
            context.insert(entry)
            for line in lines {
                line.companyID = companyID
                line.entry = entry
                context.insert(line)
            }
        }
        try context.save()
        // El 1.º pago de 2026 ya hecho: del 1 al 15 de abril el que toca es el 2.º, no el 1.º.
        try books.recordEstimatedTaxPayment(taxYear: 2026, period: 1, date: try day(4, 10), amount: 50_000, fromAccountID: checking.id)
    }

    private func diaryReads(_ work: () throws -> Void) rethrows -> Int {
        let reads = DiaryReads()
        try DiaryReads.$current.withValue(reads) { try work() }
        return reads.count
    }

    @Test("El diario con sus líneas de una vez da las mismas líneas que asiento por asiento")
    func ledgerLines() throws {
        let before = try books.postedEntries().flatMap { entry in
            (entry.lines ?? []).compactMap { line in
                line.account.map { LedgerLine(accountID: $0.id, date: entry.date, debit: line.ledgerDebit, credit: line.ledgerCredit, entryID: entry.id) }
            }
        }
        func key(_ line: LedgerLine) -> String { "\(line.entryID)|\(line.accountID)|\(line.debit)|\(line.credit)|\(line.date.timeIntervalSince1970)" }
        let now = try books.ledgerLines()
        #expect(now.count == 482)
        #expect(now.map(key).sorted() == before.map(key).sorted())
    }

    @Test("El aviso del pago al IRS, cada día de 2026: el mismo que sale del resumen de impuestos estimados")
    func estimatedTaxEveryDay() throws {
        var date = try day(1, 1)
        var shown = 0
        while calendar.component(.year, from: date) == 2026 {
            let tax = try books.notices(asOf: date, calendar: calendar).filter { $0.kind == .estimatedTaxDue }
            // Como antes: el resumen entero y, si vence en 15 días, no está pagado y queda algo, el aviso.
            let summary = try #require(try books.estimatedTaxSummary(today: date, calendar: calendar))
            let owed = summary.focus.toSetAside - summary.focus.paid
            let expected = (0...15).contains(summary.daysLeft) && !summary.focus.isPaid && owed > 0
            #expect(tax.count == (expected ? 1 : 0), "\(date)")
            if expected {
                #expect(tax.first?.amount == owed && tax.first?.days == summary.daysLeft, "\(date)")
                shown += 1
            }
            date = try #require(calendar.date(byAdding: .day, value: 1, to: date))
        }
        // Que la prueba no pase en vacío: hay aviso en las cuatro ventanas del año (unos 16 días cada una, salvo la del
        // 1.º, que ya se pagó).
        #expect(shown >= 40)
    }

    @Test("Lejos del pago al IRS y sin presupuesto, la campana no lee el diario; cerca, una vez")
    func readsOnlyNearTheDueDate() throws {
        // 1-mar: el 1.º vence el 15-abr (45 días).
        #expect(try diaryReads { _ = try books.notices(asOf: try day(3, 1), calendar: calendar) } == 0)
        // 5-abr: el 1.º está pagado, así que toca el 2.º (15-jun).
        #expect(try diaryReads { _ = try books.notices(asOf: try day(4, 5), calendar: calendar) } == 0)
        // 5-jun: el 2.º vence en 10 días.
        let reads = try diaryReads { _ = try books.notices(asOf: try day(6, 5), calendar: calendar) }
        #expect(reads == 1)
        #expect(try books.notices(asOf: try day(6, 5), calendar: calendar).contains { $0.kind == .estimatedTaxDue })
    }
}
