import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// Arreglos de rendimiento de la revisión 2 (importar un CSV, conciliar y los avisos): dan lo mismo que antes. Las
/// versiones de antes están copiadas aquí para compararlas.
@MainActor
@Suite("Rendimiento: importar, conciliar y avisos dan lo mismo que antes")
struct RendimientoDatosTests {
    let container: ModelContainer
    let books: Bookkeeper
    let calendar = Calendar.current
    let today = Calendar.current.startOfDay(for: Date())

    init() throws {
        container = try ChirograStore.makeContainer(inMemory: true)
        books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Rendimiento LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
    }

    var context: ModelContext { container.mainContext }

    func account(_ code: String) throws -> Account {
        try #require(try books.accounts().first { $0.code == code })
    }

    func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }

    // MARK: Importar

    /// `alreadyImportedCount` de antes: leía todos los movimientos de la cuenta.
    func alreadyImportedBefore(_ lines: [BankStatementLine], in account: Account) throws -> Int {
        let accountID: UUID? = account.id
        var seen = Set(try books.fetch(BankTransaction.self, #Predicate { $0.accountID == accountID }).map(\.externalID))
        var repeated = 0
        for line in BankStatementLine.assigningStableIDs(lines) {
            if seen.contains(line.externalID) { repeated += 1 } else { seen.insert(line.externalID) }
        }
        return repeated
    }

    @Test("Ya importados: lo mismo que leyendo toda la cuenta (por tandas de ids, también ignorados y repetidos en el archivo)")
    func alreadyImported() throws {
        let checking = try account("1010")
        let card = try #require(try books.accounts().first { $0.subtype == .creditCard })
        // 1.300 en la cuenta (más de dos tandas), unos ignorados; los mismos ids en otra cuenta no cuentan.
        let existing = (0..<1_300).map { i in
            BankStatementLine(date: day(-(i % 300) - 1), amount: Int64(-100 - i), details: "Mov \(i)", externalID: "ref:\(i)")
        }
        try books.importStatementLines(existing, source: .csv, into: checking, applyRules: false)
        for transaction in try books.bankInbox(account: checking).prefix(50) { transaction.status = .ignored }
        try context.save()
        try books.importStatementLines((1_300..<1_500).map { i in
            BankStatementLine(date: day(-1), amount: -5, details: "Otra \(i)", externalID: "ref:\(i)")
        }, source: .csv, into: card, applyRules: false)
        // Sin id del banco: con su hash estable (dos iguales el mismo día son dos).
        let noID = [BankStatementLine(date: day(-2), amount: -999, details: "Café"), BankStatementLine(date: day(-2), amount: -999, details: "Café")]
        try books.importStatementLines([noID[0]], source: .csv, into: checking, applyRules: false)

        // El archivo: la mitad ya está, otra mitad nueva, repetidos dentro del archivo y los de la otra cuenta.
        var file = (650..<1_500).map { i in
            BankStatementLine(date: day(-1), amount: -1, details: "Archivo \(i)", externalID: "ref:\(i)")
        }
        file += file.prefix(30) + noID + noID
        let now = try books.alreadyImportedCount(file, in: checking)
        #expect(now == (try alreadyImportedBefore(file, in: checking)))
        // 650 que ya están, 30 repetidos en el archivo y el primer café (los otros tres son la 2.ª, 3.ª y 4.ª vez).
        #expect(now == 650 + 30 + 1)
        #expect(try books.alreadyImportedCount([], in: checking) == 0)
        #expect(try books.alreadyImportedCount(file, in: card) == (try alreadyImportedBefore(file, in: card)))
    }

    // MARK: Conciliar

    /// `reconciliationLines` de antes: leía la fecha y el número del asiento en cada comparación al ordenar.
    func reconciliationLinesBefore(_ reconciliation: Reconciliation) throws -> [JournalLine] {
        guard let account = try books.account(id: reconciliation.accountID) else { return [] }
        let limit = Bookkeeper.endOfDay(reconciliation.statementDate, calendar)
        return (account.lines ?? []).filter { line in
            guard let entry = line.entry, entry.status == .posted else { return false }
            return line.reconciliationID == reconciliation.id || (line.reconciliationID == nil && entry.date <= limit)
        }
        .sorted { ($0.entry?.date ?? .distantPast, $0.entry?.number ?? 0) < ($1.entry?.date ?? .distantPast, $1.entry?.number ?? 0) }
    }

    @Test("Conciliar: las mismas partidas en el mismo orden, y las emparejadas con el banco como antes")
    func reconciliationLines() throws {
        let checking = try account("1010")
        let supplies = try account("6500")
        try books.recordOpeningBalances(bank: 500_000, on: day(-60))
        // Varios el mismo día (el número desempata), uno anulado, uno después del extracto.
        var expenses: [Expense] = []
        for i in 0..<40 {
            expenses.append(try books.createExpense(ExpenseInput(date: day(-50 + i % 7), payee: "Gasto \(i)", paymentAccountID: checking.id,
                                                                 lines: [.init(amount: Int64(1_000 + i), accountID: supplies.id)])))
        }
        try books.void(expenses[3])
        _ = try books.createExpense(ExpenseInput(date: day(-1), payee: "Después", paymentAccountID: checking.id,
                                                 lines: [.init(amount: 77, accountID: supplies.id)]))
        // Dos emparejadas con el banco.
        try books.importStatementLines([BankStatementLine(date: day(-49), amount: -1_001, details: "GASTO 1", externalID: "b1"),
                                        BankStatementLine(date: day(-48), amount: -1_002, details: "GASTO 2", externalID: "b2")],
                                       source: .ofx, into: checking, applyRules: false)
        for transaction in try books.bankInbox(account: checking) {
            if let candidate = try books.matchCandidates(for: transaction).first?.line { try books.match(transaction, to: candidate) }
        }
        // Una terminada con algunas marcadas y una abierta después.
        let first = try books.startReconciliation(for: checking, statementDate: day(-45), endingBalance: 0)
        let firstLines = try books.reconciliationLines(first)
        #expect(firstLines.map(\.id) == (try reconciliationLinesBefore(first)).map(\.id))
        try books.setCleared(Array(firstLines.prefix(5)), true, in: first)
        try books.updateReconciliation(first, endingBalance: try books.summary(of: first).clearedBalance)
        try books.completeReconciliation(first)

        let open = try books.startReconciliation(for: checking, statementDate: day(-5), endingBalance: 0)
        try books.setCleared(Array(try books.reconciliationLines(open).suffix(3)), true, in: open)
        let lines = try books.reconciliationLines(open)
        #expect(lines.map(\.id) == (try reconciliationLinesBefore(open)).map(\.id))
        #expect(lines.count > 30)
        let matched = try books.bankMatchedLineIDs(open)
        #expect(matched.count == 2)
        #expect(try books.suggestedClearedLines(open).map(\.id) == lines.filter { $0.reconciliationID == nil && matched.contains($0.id) }.map(\.id))
    }

    // MARK: Avisos

    @Test("Avisos a varias fechas con una sola lectura del diario: lo mismo que pedirlos uno a uno")
    func noticeReading() throws {
        let sample = try ChirograStore.makeContainer(inMemory: true)
        try SampleData.populate(sample.mainContext, today: today)
        let books = Bookkeeper(context: sample.mainContext)
        // Algo más que avise: un presupuesto excedido este mes y una factura por pagar que vence en unos días.
        let category = try #require(try books.accounts().first { $0.code == "6500" })
        let budget = try #require(try books.budgets().first)
        try books.setBudgetAmounts(Array(repeating: 1, count: 12), account: category, in: budget)
        let bank = try #require(try books.accounts().first { $0.code == "1010" })
        _ = try books.createExpense(ExpenseInput(date: today, payee: "Tienda", paymentAccountID: bank.id,
                                                 lines: [.init(amount: 5_000, accountID: category.id)]))
        let vendor = Vendor(name: "Papelería")
        books.insert(vendor)
        let bill = Bill(vendor: vendor, vendorNumber: "P-1", billDate: day(-2), dueDate: day(4))
        books.insert(bill)
        let billLine = BillLine(details: "Papel", amount: 3_000, accountID: category.id)
        billLine.bill = bill
        books.insert(billLine)
        try books.record(bill)
        for basis in AccountingBasis.allCases {
            let reading = books.noticeReading(calendar: calendar, basis: basis)
            var dates: [Date] = []
            for offset in -3..<20 {
                for hour in [0, 9, 23] { dates.append(calendar.date(byAdding: .hour, value: hour, to: day(offset))!) }
            }
            // Una fecha repetida sale igual (de lo ya calculado).
            dates.append(dates[5])
            var kinds = Set<NoticeKind>()
            for date in dates {
                let one = try books.notices(asOf: date, calendar: calendar, basis: basis)
                #expect(try reading.notices(asOf: date) == one)
                kinds.formUnion(one.map(\.kind))
            }
            #expect(kinds.isSuperset(of: [.overdueInvoice, .billDueSoon, .budgetExceeded]))
        }
    }
}
