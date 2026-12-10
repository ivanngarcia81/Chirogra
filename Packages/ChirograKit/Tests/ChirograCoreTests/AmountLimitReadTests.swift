import Foundation
import Testing
@testable import ChirograCore

/// Tope de importes, lo que llega de fuera (revisión 2 del 9-dic, arreglado en la 3): datos que ya pasan del tope
/// (escritos por la 1.4 en otro aparato y llegados por iCloud, o de una copia restaurada) ya no cierran la app en los
/// totales, y el lector de recibos ya no convierte sin tope. Las que antes cerraban la app son pruebas de salida: el
/// proceso hijo termina bien y, dentro, `precondition` comprueba el resultado.
@Suite("Tope de importes: lo que llega de fuera")
struct AmountLimitReadTests {

    // MARK: Totales de los reportes con importes imposibles

    @Test("Resultados (lo que usa Inicio): totalExpenses se queda al máximo en vez de desbordar")
    func incomeStatementTotalsSaturate() async {
        await #expect(processExitsWith: .success) {
            let bank = LedgerAccount(id: UUID(), code: "1010", name: "Banco", subtype: .bank)
            let materials = LedgerAccount(id: UUID(), code: "6100", name: "Materiales", subtype: .operatingExpense)
            let office = LedgerAccount(id: UUID(), code: "6200", name: "Oficina", subtype: .operatingExpense)
            let big = Int64.max / 2 + 1
            let now = Date()
            let lines = [
                LedgerLine(accountID: materials.id, date: now, debit: big, credit: 0),
                LedgerLine(accountID: bank.id, date: now, debit: 0, credit: big),
                LedgerLine(accountID: materials.id, date: now, debit: big, credit: 0),
                LedgerLine(accountID: bank.id, date: now, debit: 0, credit: big),
                LedgerLine(accountID: office.id, date: now, debit: 1_000, credit: 0),
                LedgerLine(accountID: bank.id, date: now, debit: 0, credit: 1_000),
            ]
            let statement = ReportBuilder.incomeStatement(accounts: [bank, materials, office], lines: lines,
                                                          from: now.addingTimeInterval(-86_400), to: now.addingTimeInterval(86_400))
            precondition(statement.totalExpenses == .max)
            precondition(statement.netIncome == -.max)
        }
    }

    @Test("Balanza: totalDebit y totalCredit se quedan al máximo con una cuenta saturada y otra cualquiera")
    func trialBalanceTotalsSaturate() async {
        await #expect(processExitsWith: .success) {
            let bank = LedgerAccount(id: UUID(), code: "1010", name: "Banco", subtype: .bank)
            let materials = LedgerAccount(id: UUID(), code: "6100", name: "Materiales", subtype: .operatingExpense)
            let office = LedgerAccount(id: UUID(), code: "6200", name: "Oficina", subtype: .operatingExpense)
            let big = Int64.max / 2 + 1
            let now = Date()
            let lines = [
                LedgerLine(accountID: materials.id, date: now, debit: big, credit: 0),
                LedgerLine(accountID: materials.id, date: now, debit: big, credit: 0),
                LedgerLine(accountID: bank.id, date: now, debit: 0, credit: big),
                LedgerLine(accountID: bank.id, date: now, debit: 0, credit: big),
                LedgerLine(accountID: office.id, date: now, debit: 1_000, credit: 0),
                LedgerLine(accountID: bank.id, date: now, debit: 0, credit: 1_000),
            ]
            let trial = ReportBuilder.trialBalance(accounts: [bank, materials, office], lines: lines, asOf: now.addingTimeInterval(86_400))
            precondition(trial.totalDebit == .max && trial.totalCredit == .max)
        }
    }

    @Test("Mayor de la cuenta: el saldo acumulado se queda al mínimo en vez de desbordar")
    func accountLedgerSaturates() async {
        await #expect(processExitsWith: .success) {
            let bank = LedgerAccount(id: UUID(), code: "1010", name: "Banco", subtype: .bank)
            let big = Int64.max / 2 + 1
            let now = Date()
            let ledger = ReportBuilder.accountLedger(account: bank, movements: [
                LedgerMovement(date: now, debit: 0, credit: big), LedgerMovement(date: now, debit: 0, credit: big),
                LedgerMovement(date: now, debit: 0, credit: 1),
            ])
            precondition(ledger.closingBalance == .min && ledger.totalCredit == .max)
            // Lo mismo si los movimientos quedan antes del rango (saldo inicial).
            let later = ReportBuilder.accountLedger(account: bank, movements: [
                LedgerMovement(date: now, debit: 0, credit: big), LedgerMovement(date: now, debit: 0, credit: big),
            ], from: now.addingTimeInterval(86_400))
            precondition(later.openingBalance == .min)
        }
    }

    @Test("Balance, flujo de efectivo, antigüedad, formulario de impuestos y presupuesto tampoco desbordan")
    func otherReportsSaturate() async {
        await #expect(processExitsWith: .success) {
            let bank = LedgerAccount(id: UUID(), code: "1010", name: "Banco", subtype: .bank)
            let loan = LedgerAccount(id: UUID(), code: "2500", name: "Préstamo", subtype: .longTermLiability)
            let sales = LedgerAccount(id: UUID(), code: "4000", name: "Ventas", subtype: .sales)
            let materials = LedgerAccount(id: UUID(), code: "6100", name: "Materiales", subtype: .operatingExpense)
            let big = Int64.max / 2 + 1
            let now = Date()
            let lines = (0..<2).flatMap { _ in [
                LedgerLine(accountID: bank.id, date: now, debit: big, credit: 0, entryID: UUID()),
                LedgerLine(accountID: sales.id, date: now, debit: 0, credit: big),
                LedgerLine(accountID: bank.id, date: now, debit: big, credit: 0),
                LedgerLine(accountID: loan.id, date: now, debit: 0, credit: big),
                LedgerLine(accountID: materials.id, date: now, debit: big, credit: 0),
                LedgerLine(accountID: bank.id, date: now, debit: 0, credit: big),
            ] }
            let accounts = [bank, loan, sales, materials]
            let (from, to) = (now.addingTimeInterval(-86_400), now.addingTimeInterval(86_400))
            let sheet = ReportBuilder.balanceSheet(accounts: accounts, lines: lines, asOf: to, fiscalYearStart: from)
            _ = (sheet.totalAssets, sheet.totalLiabilities, sheet.totalEquity, sheet.isBalanced)
            let flow = ReportBuilder.cashFlow(accounts: accounts, lines: lines, from: from, to: to)
            _ = (flow.operatingTotal, flow.netCashChange, flow.isReconciled)
            let aging = ReportBuilder.aging(items: [.init(party: "A", document: "1", dueDate: now, balance: big),
                                                    .init(party: "A", document: "2", dueDate: now, balance: big)], asOf: now)
            precondition(aging.total == .max && aging.total(for: .current) == .max)
            let summary = ReportBuilder.taxFormSummary(form: .scheduleC, year: 2026, accounts: accounts, lines: lines, from: from, to: to) { _ in
                TaxFormCatalog.lines(for: .scheduleC, year: 2026).first
            }
            _ = (summary.totalIncome, summary.totalDeductions)
            let budget = ReportBuilder.budgetVsActual(accounts: accounts, lines: lines, budget: [materials.id: [big, big]],
                                                      periods: [.init(start: from, end: to), .init(start: to, end: to)])
            _ = (budget.actualNetIncome, budget.budgetedNetIncome, budget.expenses.map(\.variance))
            precondition(budget.expenses.first?.totalBudget == .max)
            precondition(SalesTaxPosition(liabilityBalance: .min) == .credit(.max))
        }
    }

    @Test("Con importes normales, los mismos totales de siempre")
    func normalAmountsUnchanged() {
        let bank = LedgerAccount(id: UUID(), code: "1010", name: "Banco", subtype: .bank)
        let office = LedgerAccount(id: UUID(), code: "6200", name: "Oficina", subtype: .operatingExpense)
        let now = Date()
        let lines = [LedgerLine(accountID: office.id, date: now, debit: 1_000, credit: 0),
                     LedgerLine(accountID: bank.id, date: now, debit: 0, credit: 1_000)]
        let trial = ReportBuilder.trialBalance(accounts: [bank, office], lines: lines, asOf: now.addingTimeInterval(86_400))
        #expect(trial.totalDebit == 1_000 && trial.totalCredit == 1_000 && trial.isBalanced)
        let statement = ReportBuilder.incomeStatement(accounts: [bank, office], lines: lines, from: now.addingTimeInterval(-86_400),
                                                      to: now.addingTimeInterval(86_400))
        #expect(statement.totalExpenses == 1_000 && statement.netIncome == -1_000)
        let ledger = ReportBuilder.accountLedger(account: bank, movements: [LedgerMovement(date: now, debit: 500, credit: 0),
                                                                            LedgerMovement(date: now, debit: 0, credit: 200)])
        #expect(ledger.closingBalance == 300 && ledger.totalDebit == 500 && ledger.totalCredit == 200)
    }

    // MARK: Recibos

    @Test("Recibo: «-92233720368547758.08» ya no cierra la app; se descarta")
    func receiptNegativeHugeAmountIsDropped() async {
        await #expect(processExitsWith: .success) {
            precondition(ReceiptRules.amounts(in: "TOTAL -92233720368547758.08").isEmpty)
        }
    }

    @Test("Recibo: lo que pasa del tope no sale convertido en otro número; se descarta")
    func receiptHugeAmountIsDropped() {
        #expect(ReceiptRules.amounts(in: "TOTAL 99999999999999999999.99").isEmpty)
        // Antes daba la vuelta y salía $0.01, un importe plausible que no está en el recibo.
        #expect(ReceiptRules.amounts(in: "TOTAL 184467440737095516.17").isEmpty)
        #expect(ReceiptRules.amounts(in: "TOTAL 100,000,000,000.01").isEmpty)
        #expect(ReceiptRules.parse(text: "GRAND TOTAL 99999999999999999999.99\nVISA 12.50").total == 1_250)
    }

    @Test("Recibo: los importes normales salen igual que antes")
    func receiptNormalAmounts() {
        #expect(ReceiptRules.amounts(in: "TOTAL -92.08") == [-9_208])
        #expect(ReceiptRules.amounts(in: "Subtotal $1,234.56  Tax 12,00") == [123_456, 1_200])
        #expect(ReceiptRules.amounts(in: "TOTAL 100,000,000,000.00") == [Money.maximumMinorUnits])
        #expect(ReceiptRules.amounts(in: "TOTAL -100,000,000,000.00") == [-Money.maximumMinorUnits])
    }

    // MARK: Money

    @Test("NaN no es un importe: siempre justo por encima del tope, y quien mira el tope lo rechaza")
    func nanIsDeterministic() {
        let values = (0..<20).map { _ in Money(decimal: .nan).minorUnits }
        #expect(Set(values) == [Money.maximumMinorUnits + 1])
        #expect(!Money.isWithinLimit(values[0]))
        #expect(Money(decimal: Decimal.quietNaN * 3).minorUnits == Money.maximumMinorUnits + 1)
    }

    @Test("Recortar al tope deja igual lo normal y deja lo imposible justo por encima, con su signo")
    func clampedToLimit() {
        let beyond = Money.maximumMinorUnits + 1
        for value: Int64 in [0, 1, -1, 123_456, -Money.maximumMinorUnits, Money.maximumMinorUnits, beyond, -beyond] {
            #expect(Money.clampedToLimit(value) == value)
        }
        #expect(Money.clampedToLimit(.max) == beyond && Money.clampedToLimit(.min) == -beyond)
        #expect(Money.clampedToLimit(beyond + 1) == beyond)
    }

    @Test("Resta saturada: igual que la normal donde no desborda; al máximo o al mínimo donde sí")
    func saturatingSubtracting() {
        #expect(Int64(10).saturatingSubtracting(3) == 7 && Int64(-10).saturatingSubtracting(-3) == -7)
        #expect(Int64(0).saturatingSubtracting(.min) == .max)
        #expect(Int64.min.saturatingSubtracting(1) == .min)
        #expect(Int64.max.saturatingSubtracting(-1) == .max)
    }

    @Test("Multiplicar con tope: mismo resultado que sin tope donde cabe; al tope, con su signo, donde no")
    func multipliedClamping() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<5_000 {
            let a = Int64.random(in: -3_000_000_000...3_000_000_000, using: &random)
            let b = Int64.random(in: -3_000_000_000...3_000_000_000, using: &random)
            let c = Int64.random(in: 1...3_000_000_000, using: &random)
            #expect(a.multiplied(by: b, dividedRoundingHalfAwayFromZeroBy: c, clampingTo: .max)
                    == a.multiplied(by: b, dividedRoundingHalfAwayFromZeroBy: c))
        }
        for (a, b, c): (Int64, Int64, Int64) in [(5, 1, 2), (-5, 1, 2), (5, -1, 2), (-15, 1, 10), (25, 1, 10), (2, 1, 3), (0, 7, 3)] {
            #expect(a.multiplied(by: b, dividedRoundingHalfAwayFromZeroBy: c, clampingTo: 1_000) == a.multiplied(by: b, dividedRoundingHalfAwayFromZeroBy: c))
        }
        let cap = Money.maximumMinorUnits
        #expect(cap.multiplied(by: 500, dividedRoundingHalfAwayFromZeroBy: 100, clampingTo: cap) == cap)
        #expect((-cap).multiplied(by: 500, dividedRoundingHalfAwayFromZeroBy: 100, clampingTo: cap) == -cap)
        #expect(Int64.max.multiplied(by: .max, dividedRoundingHalfAwayFromZeroBy: 1, clampingTo: cap) == cap)
        #expect(Int64.min.multiplied(by: .max, dividedRoundingHalfAwayFromZeroBy: 100, clampingTo: cap) == -cap)
        // Justo en el tope: 199.5 redondea a 200, que ya es el tope; 199.4 queda en 199.
        #expect(Int64(3_990).multiplied(by: 1, dividedRoundingHalfAwayFromZeroBy: 20, clampingTo: 200) == 200)
        #expect(Int64(1_994).multiplied(by: 1, dividedRoundingHalfAwayFromZeroBy: 10, clampingTo: 200) == 199)
        #expect(Int64(2_010).multiplied(by: 1, dividedRoundingHalfAwayFromZeroBy: 10, clampingTo: 200) == 200)
    }
}
