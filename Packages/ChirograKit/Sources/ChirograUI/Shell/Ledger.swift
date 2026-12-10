import ChirograCore
import ChirograData
import Foundation

/// Vista de solo lectura del libro mayor a partir de los resultados de `@Query`.
/// Los cálculos de saldos y reportes los hace `ChirograCore`; aquí solo se adaptan los modelos.
struct Ledger {
    let accounts: [Account]
    let ledgerAccounts: [LedgerAccount]
    let lines: [LedgerLine]

    init(accounts: [Account], lines: [JournalLine]) {
        self.accounts = accounts
        self.ledgerAccounts = accounts.map(\.ledgerAccount)
        // Con los importes recortados al tope (`JournalLine.ledgerDebit`): uno imposible ya guardado no cierra la app.
        self.lines = lines.compactMap { line in
            guard let entry = line.entry, entry.status == .posted, let accountID = line.account?.id else { return nil }
            return LedgerLine(accountID: accountID, date: entry.date, debit: line.ledgerDebit, credit: line.ledgerCredit)
        }
    }

    func balance(of account: Account, asOf: Date? = nil) -> Int64 {
        ReportBuilder.balance(of: account.ledgerAccount, lines: lines, asOf: asOf)
    }

    /// Saldo como lo ve el usuario en Banca e Inicio: lo que hay en la cuenta, y en negativo lo que se debe de
    /// una tarjeta de crédito. En el plan de cuentas y el libro mayor se muestra el saldo contable (positivo).
    func cashBalance(of account: Account) -> Int64 {
        account.subtype == .creditCard ? -balance(of: account) : balance(of: account)
    }

    var moneyAccounts: [Account] {
        accounts.filter { $0.subtype.isMoneyAccount && !$0.isArchived }
    }

    /// Efectivo disponible: caja y bancos (las tarjetas restan).
    var availableCash: Int64 {
        moneyAccounts.reduce(0) { total, account in
            let balance = self.balance(of: account)
            switch account.subtype {
            case .creditCard: return total.saturatingSubtracting(balance)
            case .undepositedFunds: return total
            default: return total.saturatingAdding(balance)
            }
        }
    }

    func incomeStatement(_ interval: DateInterval) -> IncomeStatement {
        ReportBuilder.incomeStatement(accounts: ledgerAccounts, lines: lines, from: interval.start, to: interval.end)
    }
}

/// Saldos de las cuentas de dinero sin leer todo el diario (revisión del 9-dic): Banca armaba `Ledger` con **todas** las
/// líneas en cada dibujo y las volvía a leer en cada guardado. Aquí cada cuenta de dinero suma solo sus líneas, por su
/// relación (`Bookkeeper.postedBalance(of:)`). Da lo mismo que `Ledger`: el saldo de una cuenta solo depende de sus
/// líneas contabilizadas. La vista se vuelve a dibujar al cambiar esas líneas: las lee en `body` (observación de
/// SwiftData) y la consulta de las cuentas cambia al añadirles o quitarles líneas.
struct MoneyBalances {
    /// Las cuentas de dinero sin archivar, en el orden de `accounts` (como `Ledger.moneyAccounts`).
    let moneyAccounts: [Account]
    private let balances: [UUID: Int64]

    init(accounts: [Account], books: Bookkeeper) {
        moneyAccounts = accounts.filter { $0.subtype.isMoneyAccount && !$0.isArchived }
        balances = Dictionary(moneyAccounts.map { ($0.id, books.postedBalance(of: $0)) }, uniquingKeysWith: { first, _ in first })
    }

    /// Saldo contable (como `Ledger.balance(of:)`). Solo de las cuentas de dinero; de otra, cero.
    func balance(of account: Account) -> Int64 { balances[account.id] ?? 0 }

    /// Como `Ledger.cashBalance(of:)`: lo que se debe de una tarjeta, en negativo.
    func cashBalance(of account: Account) -> Int64 {
        account.subtype == .creditCard ? -balance(of: account) : balance(of: account)
    }
}

extension DateInterval {
    static func month(containing date: Date, offset: Int = 0, calendar: Calendar = .current) -> DateInterval {
        let shifted = calendar.date(byAdding: .month, value: offset, to: date) ?? date
        return calendar.dateInterval(of: .month, for: shifted) ?? DateInterval(start: shifted, duration: 0)
    }
}

extension Array where Element == Account {
    func filtered(_ include: (AccountSubtype) -> Bool) -> [Account] {
        filter { !$0.isArchived && $0.isLeaf && include($0.subtype) }
    }
}
