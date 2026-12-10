import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// Tope de importes con asientos que ya están en los libros por encima de él (revisión 2 del 9-dic, arreglado en la 3):
/// escritos por la 1.4 en otro aparato y llegados por iCloud, o de una copia de la 1.4. Se leen recortados, se pueden
/// revertir o anular, y una copia con ellos no se restaura.
@MainActor
@Suite("Tope de importes: asientos ya guardados por encima del tope")
struct AmountLimitDataTests {
    let container: ModelContainer
    let books: Bookkeeper
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ChirograStore.makeContainer(inMemory: true)
        books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
        try books.setUpCompany(legalName: "Prueba LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
    }

    func account(_ code: String) throws -> Account {
        try #require(try books.accounts().first { $0.code == code })
    }

    /// Lo que deja la 1.4 (sin tope) o iCloud: el asiento y sus líneas, sin pasar por el validador de la 1.5.
    @discardableResult
    static func insertLegacyEntry(amount: Int64, in books: Bookkeeper, debit: String = "6500", credit: String = "1010") throws -> JournalEntry {
        let accounts = try books.accounts()
        guard let debitAccount = accounts.first(where: { $0.code == debit }),
              let creditAccount = accounts.first(where: { $0.code == credit }) else { throw BookkeepingError.unknownAccount }
        let entry = JournalEntry(number: 9_999, date: Date(), memo: "Gasto de la 1.4", source: .manual)
        books.insert(entry)
        let debitLine = JournalLine(account: debitAccount, debit: amount, credit: 0, memo: "", order: 0)
        let creditLine = JournalLine(account: creditAccount, debit: 0, credit: amount, memo: "", order: 1)
        debitLine.entry = entry
        creditLine.entry = entry
        books.insert(debitLine)
        books.insert(creditLine)
        try books.context.save()
        return entry
    }

    // MARK: Revertir y anular

    @Test("Un asiento de la 1.4 por encima del tope se puede revertir, y los saldos vuelven a cero")
    func legacyOverCapEntryCanBeReversed() throws {
        let entry = try Self.insertLegacyEntry(amount: Money.maximumMinorUnits * 10, in: books)
        let reversal = try books.reverse(entry)
        #expect(entry.isReversed && reversal.reversesEntryID == entry.id)
        #expect(reversal.totalDebits == Money.maximumMinorUnits * 10)
        let (supplies, bank) = (try account("6500"), try account("1010"))
        #expect(books.postedBalance(of: supplies) == 0 && books.postedBalance(of: bank) == 0)
    }

    @Test("Un gasto con el asiento por encima del tope se puede anular")
    func legacyOverCapExpenseCanBeVoided() throws {
        let checking = try account("1010")
        let supplies = try account("6500")
        let expense = try books.createExpense(ExpenseInput(date: Date(), payee: "Ferretería", paymentAccountID: checking.id,
                                                           lines: [.init(amount: 4_500, accountID: supplies.id)]))
        // Como si la 1.4 lo hubiera guardado con un importe imposible.
        let entry = try #require(try books.entry(id: expense.journalEntryID))
        for line in entry.lines ?? [] {
            if line.debit > 0 { line.debit = Int64.max / 2 } else { line.credit = Int64.max / 2 }
        }
        try context.save()
        try books.void(expense)
        #expect(expense.isVoid && entry.isReversed)
        #expect(books.postedBalance(of: supplies) == 0)
    }

    @Test("Revertir no sirve para crear asientos nuevos por encima del tope")
    func newOverCapEntriesStillRejected() throws {
        let draft = JournalEntryDraft(date: Date(), memo: "Nuevo", lines: [.debit(try account("6500").id, Money.maximumMinorUnits + 1),
                                                                          .credit(try account("1010").id, Money.maximumMinorUnits + 1)])
        #expect(throws: BookkeepingError.invalidEntry(.amountTooLarge(index: 0))) { try books.post(draft) }
        #expect(throws: BookkeepingError.invalidEntry(.amountTooLarge(index: 0))) { try books.validate(draft) }
        #expect(try books.postedEntries().isEmpty)
    }

    // MARK: Leer para los cálculos

    @Test("Las líneas por encima del tope se leen recortadas: reportes y saldos no cierran la app")
    func overCapLinesAreReadClamped() async {
        await #expect(processExitsWith: .success) {
            await MainActor.run {
                do {
                    let container = try ChirograStore.makeContainer(inMemory: true)
                    let books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
                    try books.setUpCompany(legalName: "Prueba LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
                    for _ in 0..<2 { try AmountLimitDataTests.insertLegacyEntry(amount: Int64.max / 2 + 1, in: books) }
                    try AmountLimitDataTests.insertLegacyEntry(amount: 1_000, in: books)
                    let beyond = Money.maximumMinorUnits + 1
                    let lines = try books.ledgerLines()
                    precondition(lines.allSatisfy { $0.debit <= beyond && $0.credit <= beyond })
                    precondition(lines.contains { $0.debit == beyond })
                    let accounts = try books.ledgerAccounts()
                    let trial = ReportBuilder.trialBalance(accounts: accounts, lines: lines, asOf: .distantFuture)
                    precondition(trial.totalDebit == trial.totalCredit && trial.totalDebit == 2 * beyond + 1_000)
                    let statement = ReportBuilder.incomeStatement(accounts: accounts, lines: lines, from: .distantPast, to: .distantFuture)
                    precondition(statement.totalExpenses == 2 * beyond + 1_000)
                    let cashBasis = try books.cashBasisLedgerLines()
                    precondition(cashBasis.allSatisfy { $0.debit <= beyond && $0.credit <= beyond })
                    let bank = try books.accounts().first { $0.code == "1010" }!
                    precondition(books.postedBalance(of: bank) == -(2 * beyond + 1_000))
                } catch {
                    preconditionFailure("\(error)")
                }
            }
        }
    }

    @Test("Líneas válidas que juntas pasan del tope: se aceptan y el saldo de la cuenta pasa de $100 mil millones")
    func balanceAboveCapIsFine() throws {
        let sixty: Int64 = 6_000_000_000_000   // $60 mil millones
        for _ in 0..<2 {
            try books.post(JournalEntryDraft(date: Date(), memo: "Aporte", lines: [.debit(try account("1010").id, sixty),
                                                                                  .credit(try account("3900").id, sixty)]))
        }
        let bank = try account("1010").ledgerAccount
        #expect(ReportBuilder.balance(of: bank, lines: try books.ledgerLines()) == 2 * sixty)
        let trial = ReportBuilder.trialBalance(accounts: try books.ledgerAccounts(), lines: try books.ledgerLines(), asOf: .distantFuture)
        #expect(trial.totalDebit == trial.totalCredit && trial.totalDebit == 2 * sixty)
    }

    // MARK: Restaurar una copia

    @Test("Una copia con una línea por encima del tope no se restaura y no cambia nada")
    func backupWithOverCapLinesIsRejected() throws {
        try Self.insertLegacyEntry(amount: Int64.max / 2 + 1, in: books)
        let backup = try BackupArchive.make(from: context, appVersion: "1.4.0")
        let target = try ChirograStore.makeContainer(inMemory: true)
        #expect(throws: BackupError.amountTooLarge) { try BackupArchive.restore(backup, into: target.mainContext) }
        #expect(try target.mainContext.fetch(FetchDescriptor<JournalLine>()).isEmpty)
        #expect(try target.mainContext.fetch(FetchDescriptor<Company>()).isEmpty)
        #expect(BackupError.amountTooLarge.errorDescription?.isEmpty == false)
    }

    @Test("Una copia con importes justo en el tope se restaura")
    func backupAtCapRestores() throws {
        try books.post(JournalEntryDraft(date: Date(), memo: "Al tope", lines: [.debit(try account("6500").id, Money.maximumMinorUnits),
                                                                               .credit(try account("1010").id, Money.maximumMinorUnits)]))
        let backup = try BackupArchive.make(from: context, appVersion: "1.5.0")
        let target = try ChirograStore.makeContainer(inMemory: true)
        try BackupArchive.restore(backup, into: target.mainContext)
        let lines = try target.mainContext.fetch(FetchDescriptor<JournalLine>())
        #expect(lines.contains { $0.debit == Money.maximumMinorUnits })
    }

    // MARK: Presupuestos

    @Test("Copiar un presupuesto con +400 % una y otra vez se queda en el tope en vez de cerrar la app")
    func repeatedBudgetCopiesStayAtCap() async {
        await #expect(processExitsWith: .success) {
            await MainActor.run {
                do {
                    let container = try ChirograStore.makeContainer(inMemory: true)
                    let books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
                    try books.setUpCompany(legalName: "Prueba LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
                    let supplies = try books.accounts().first { $0.code == "6500" }!
                    var budget = try books.createBudget(name: "Base", fiscalYear: 2026)
                    try books.setBudgetAmount(100_000_000, account: supplies, month: 1, in: budget)       // $1 millón
                    for copy in 1...12 {
                        budget = try books.createBudget(name: "Copia \(copy)", fiscalYear: 2026, copying: budget, factorPercent: 500)
                    }
                    precondition(budget.amount(accountID: supplies.id, month: 1) == Money.maximumMinorUnits)
                    let report = try books.budgetVsActual(budget)
                    precondition(report.expenses.first?.totalBudget == Money.maximumMinorUnits)
                    // Y hacia abajo, con su signo.
                    let negative = try books.createBudget(name: "Negativo", fiscalYear: 2026, copying: budget, factorPercent: -500)
                    precondition(negative.amount(accountID: supplies.id, month: 1) == -Money.maximumMinorUnits)
                } catch {
                    preconditionFailure("\(error)")
                }
            }
        }
    }

    @Test("Totales del asiento y del presupuesto con importes imposibles ya guardados: al máximo, sin cerrar la app")
    func modelTotalsSaturate() async {
        await #expect(processExitsWith: .success) {
            await MainActor.run {
                do {
                    let container = try ChirograStore.makeContainer(inMemory: true)
                    let books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
                    try books.setUpCompany(legalName: "Prueba LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
                    let accounts = try books.accounts()
                    let supplies = accounts.first { $0.code == "6500" }!, bank = accounts.first { $0.code == "1010" }!
                    // Un asiento con dos líneas del mismo lado que juntas pasan de `Int64.max` (una copia vieja, iCloud).
                    let big = Int64.max / 2 + 1
                    let entry = JournalEntry(number: 9_999, date: Date(), memo: "Imposible", source: .manual)
                    books.insert(entry)
                    for (index, (account, debit, credit)) in [(supplies, big, Int64(0)), (supplies, big, 0), (bank, 0, big), (bank, 0, big)].enumerated() {
                        let line = JournalLine(account: account, debit: debit, credit: credit, memo: "", order: index)
                        line.entry = entry
                        books.insert(line)
                    }
                    // Un presupuesto copiado muchas veces antes del tope: meses enormes en la misma cuenta.
                    let budget = try books.createBudget(name: "Viejo", fiscalYear: 2026)
                    for month in 1...12 {
                        let line = BudgetLine(accountID: supplies.id, month: month, amount: big)
                        line.budget = budget
                        books.insert(line)
                    }
                    let extra = BudgetLine(accountID: supplies.id, month: 1, amount: big)
                    extra.budget = budget
                    books.insert(extra)
                    try container.mainContext.save()
                    precondition(entry.totalDebits == .max && entry.totalCredits == .max)
                    precondition(budget.total == .max && budget.amount(accountID: supplies.id, month: 1) == .max)
                    precondition(budget.amount(accountID: supplies.id, month: 2) == big)
                } catch {
                    preconditionFailure("\(error)")
                }
            }
        }
    }

    @Test("Copiar un presupuesto con importes normales da lo mismo que antes")
    func budgetCopyUnchanged() throws {
        let supplies = try account("6500")
        let budget = try books.createBudget(name: "Base", fiscalYear: 2026)
        try books.setBudgetAmount(100_001, account: supplies, month: 1, in: budget)
        let copy = try books.createBudget(name: "Optimista", fiscalYear: 2026, copying: budget, factorPercent: 110)
        #expect(copy.amount(accountID: supplies.id, month: 1) == 110_001)
        let down = try books.createBudget(name: "Prudente", fiscalYear: 2026, copying: budget, factorPercent: 95)
        #expect(down.amount(accountID: supplies.id, month: 1) == 95_001)
    }
}
