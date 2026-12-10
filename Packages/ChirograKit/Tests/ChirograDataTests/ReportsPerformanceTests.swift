import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// Los impuestos estimados y los avisos con un diario grande (dos años, 3.000 líneas). Inicio los calcula cada vez que
/// se dibuja, y cada trimestre volvía a leer todo el diario: el resumen lo leía cuatro veces y los avisos cinco (con un
/// presupuesto). Ahora es una sola lectura, y los números tienen que salir iguales que con cada reporte por separado.
@MainActor
@Suite("Reportes: una sola lectura del diario")
struct ReportsPerformanceTests {
    let container: ModelContainer
    let books: Bookkeeper
    let supplies: Account
    /// A cinco días del pago al IRS que toca: sale su aviso.
    let asOf: Date
    let calendar = Calendar.current

    init() throws {
        container = try ChirograStore.makeContainer(inMemory: true)
        let context = container.mainContext
        books = Bookkeeper(context: context, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Grande LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        let accounts = try books.accounts()
        let checking = try #require(accounts.first { $0.code == "1010" })
        let income = try #require(accounts.first { $0.type == .income && $0.isPostable })
        supplies = try #require(accounts.first { $0.code == "6500" })
        let due = try #require(EstimatedTaxCalendar.focus(today: Date(), isPaid: { _ in false }, calendar: calendar)).due
        asOf = try #require(calendar.date(byAdding: .day, value: -5, to: calendar.startOfDay(for: due)))
        // 1.500 asientos en los dos años hasta `asOf` (un cobro y dos gastos de cada tres), guardados de una vez: con
        // `post`, uno a uno, la prueba tardaría minutos.
        let companyID = try books.resolvedCompanyID()
        for i in 0..<1_500 {
            let date = try #require(calendar.date(byAdding: .day, value: -(i % 730), to: asOf))
            let entry = JournalEntry(number: i + 1, date: date, memo: "Asiento \(i)", source: .manual)
            let isSale = i % 3 == 0
            let amount: Int64 = isSale ? 5_000 : 1_000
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
        // Un dólar al mes de materiales: el mes de `asOf` se pasa.
        let budget = try books.createBudget(name: "Gastos", fiscalYear: calendar.component(.year, from: asOf))
        try books.setAnnualBudget(1_200, account: supplies, in: budget, calendar: calendar)
    }

    /// Cuántas veces lee `work` el diario entero. Antes se medía el tiempo contra una lectura (la más rápida de tres),
    /// y en GitHub, con todas las pruebas a la vez, fallaba sin motivo (revisión externa del 10-dic): contar no depende
    /// de la máquina.
    private func diaryReads(_ work: () throws -> Void) rethrows -> Int {
        let reads = DiaryReads()
        try DiaryReads.$current.withValue(reads) { try work() }
        return reads.count
    }

    @Test("Impuestos estimados: los trimestres con una lectura del diario y los mismos números", arguments: AccountingBasis.allCases)
    func estimatedTax(basis: AccountingBasis) throws {
        let summary = try #require(try books.estimatedTaxSummary(today: asOf, basis: basis, calendar: calendar))
        // La ganancia de cada trimestre, igual que el estado de resultados de ese trimestre leído aparte.
        let accounts = try books.ledgerAccounts()
        let lines = try books.ledgerLines(basis: basis)
        let endOfToday = try #require(calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: asOf))).addingTimeInterval(-1)
        for row in summary.rows {
            let expected = row.isStarted
                ? ReportBuilder.incomeStatement(accounts: accounts, lines: lines, from: row.period.start,
                                                to: min(row.period.end.addingTimeInterval(-1), endOfToday)).netIncome
                : 0
            #expect(row.profit == expected, "Trimestre \(row.period.number)")
        }
        #expect(summary.rows.filter(\.isStarted).count >= 2)
        #expect(summary.focus.profit > 0)

        // Antes, una lectura del diario por trimestre empezado (2 a 4); ahora, una.
        #expect(try diaryReads { _ = try books.ledgerLines(basis: basis) } == 1)
        #expect(try diaryReads { _ = try books.estimatedTaxSummary(today: asOf, basis: basis, calendar: calendar) } == 1)
    }

    @Test("Avisos: presupuesto e impuestos estimados con una lectura del diario y los mismos avisos", arguments: AccountingBasis.allCases)
    func notices(basis: AccountingBasis) throws {
        let notices = try books.notices(asOf: asOf, calendar: calendar, basis: basis)

        // Presupuesto excedido: lo mismo que el real contra presupuesto de ese mes.
        let budget = try #require(try books.budgets().first)
        let report = try books.budgetVsActual(budget, grouping: .month, basis: basis, calendar: calendar)
        let month = try #require(try books.months(ofFiscalYear: budget.fiscalYear, calendar: calendar).firstIndex { $0.start <= asOf && asOf <= $0.end })
        let row = try #require(report.expenses.first { $0.account.id == supplies.id })
        let exceeded = notices.filter { $0.kind == .budgetExceeded }
        #expect(exceeded.count == 1)
        #expect(exceeded.first?.amount == row.actual[month] - row.budget[month])

        // El pago al IRS en cinco días: lo que queda por apartar del trimestre.
        let summary = try #require(try books.estimatedTaxSummary(today: asOf, basis: basis, calendar: calendar))
        let tax = notices.filter { $0.kind == .estimatedTaxDue }
        #expect(tax.count == 1)
        #expect(tax.first?.amount == summary.focus.toSetAside - summary.focus.paid)
        #expect(tax.first?.days == 5)

        // Antes, una lectura por trimestre más la del presupuesto (3 a 5); ahora, una para todos.
        #expect(try diaryReads { _ = try books.notices(asOf: asOf, calendar: calendar, basis: basis) } == 1)
    }
}
