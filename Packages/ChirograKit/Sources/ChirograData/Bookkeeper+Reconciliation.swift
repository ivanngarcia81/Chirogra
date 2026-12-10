import ChirograCore
import Foundation
import SwiftData

// MARK: - Sesión de conciliación (DISEÑO §4.6, docs/DATOS-V4.md §2.5)
//
// Se abre con la fecha y el saldo final del extracto; el saldo inicial es el final de la última conciliación terminada
// de la cuenta (o el que se dé, la primera vez). Se marcan las líneas del diario que salen en el extracto
// (`JournalLine.reconciliationID`); cuando saldo inicial + marcadas = saldo final del extracto (diferencia 0) se
// termina. Después, revertir o editar un asiento con líneas conciliadas falla con `BookkeepingError.reconciledLines`
// salvo con `allowingReconciledChanges()` (la UI avisa y pide confirmación). Los saldos van en el lado normal de la
// cuenta: en un banco, lo que hay; en una tarjeta, lo que se debe.

/// Estado de una conciliación.
public struct ReconciliationSummary: Sendable, Equatable {
    public var beginningBalance: Int64
    public var statementEndingBalance: Int64
    /// Marcadas que aumentan el saldo (depósitos; en una tarjeta, compras).
    public var clearedIncreases: Int64
    /// Marcadas que lo disminuyen (pagos y cargos; en una tarjeta, pagos y devoluciones), en positivo.
    public var clearedDecreases: Int64
    public var clearedCount: Int

    /// Saldo inicial + marcadas.
    public var clearedBalance: Int64 { beginningBalance + clearedIncreases - clearedDecreases }
    /// Saldo final del extracto − saldo marcado: tiene que llegar a 0 para terminar.
    public var difference: Int64 { statementEndingBalance - clearedBalance }
    public var isBalanced: Bool { difference == 0 }
}

extension Bookkeeper {

    /// Conciliaciones de una cuenta (o de todas), de la más reciente a la más antigua.
    public func reconciliations(for account: Account? = nil) throws -> [Reconciliation] {
        let accountID: UUID? = account?.id
        let all = account == nil
        return try fetch(Reconciliation.self, #Predicate { all || $0.accountID == accountID },
                         sortBy: [SortDescriptor(\.statementDate, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)])
    }

    /// La que está abierta para la cuenta, si hay.
    public func openReconciliation(for account: Account) throws -> Reconciliation? {
        try reconciliations(for: account).first { !$0.isCompleted }
    }

    public func lastCompletedReconciliation(for account: Account) throws -> Reconciliation? {
        try reconciliations(for: account).first(where: \.isCompleted)
    }

    /// Abre una conciliación. Solo una abierta por cuenta, con fecha posterior a la última terminada. Saldo inicial: el
    /// final de la última terminada o, si no hay, `beginningBalance` (0 por defecto: entonces el asiento de saldos
    /// iniciales es una línea más que marcar).
    @discardableResult
    public func startReconciliation(for account: Account, statementDate: Date, endingBalance: Int64,
                                    beginningBalance: Int64? = nil, calendar: Calendar = .current) throws -> Reconciliation {
        guard account.subtype.isMoneyAccount else {
            throw BookkeepingError.invalidState(String(localized: "Elige una cuenta de banco, caja o tarjeta para el pago."))
        }
        guard try openReconciliation(for: account) == nil else {
            throw BookkeepingError.invalidState(String(localized: "Ya hay una conciliación abierta para esta cuenta."))
        }
        let last = try lastCompletedReconciliation(for: account)
        if let last, calendar.startOfDay(for: statementDate) <= calendar.startOfDay(for: last.statementDate) {
            throw BookkeepingError.invalidState(String(localized: "La fecha del extracto debe ser posterior a la de la última conciliación."))
        }
        let reconciliation = Reconciliation(accountID: account.id, statementDate: calendar.startOfDay(for: statementDate),
                                            statementEndingBalance: endingBalance,
                                            beginningBalance: last?.statementEndingBalance ?? beginningBalance ?? 0)
        insert(reconciliation)
        audit("Reconciliation", reconciliation.id, "start", String(localized: "Conciliación abierta: \(account.maskedName)"))
        try saveOrRollback()
        return reconciliation
    }

    /// Cambia la fecha o el saldo final del extracto de una conciliación abierta.
    public func updateReconciliation(_ reconciliation: Reconciliation, statementDate: Date? = nil, endingBalance: Int64? = nil,
                                     calendar: Calendar = .current) throws {
        try ensureOpen(reconciliation)
        if let statementDate { reconciliation.statementDate = calendar.startOfDay(for: statementDate) }
        if let endingBalance { reconciliation.statementEndingBalance = endingBalance }
        try saveOrRollback()
    }

    /// Líneas que se pueden marcar: las de la cuenta, de asientos contabilizados con fecha hasta la del extracto, sin
    /// conciliar en otra; las ya marcadas en esta van incluidas. Por fecha.
    public func reconciliationLines(_ reconciliation: Reconciliation, calendar: Calendar = .current) throws -> [JournalLine] {
        guard let account = try account(id: reconciliation.accountID) else { return [] }
        let limit = Self.endOfDay(reconciliation.statementDate, calendar)
        let id = reconciliation.id
        // Las líneas de la cuenta (las de `account.lines`) con sus asientos en una sola lectura: leer cada asiento por
        // separado era más de la mitad del tiempo. La fecha y el número del asiento se leen una vez por línea, no en cada
        // comparación al ordenar: con 10.000 líneas en la cuenta, eso tardaba segundos.
        let accountID = account.id
        var descriptor = FetchDescriptor<JournalLine>(predicate: #Predicate { $0.account?.id == accountID })
        descriptor.relationshipKeyPathsForPrefetching = [\.entry]
        return try context.fetch(descriptor).compactMap { line -> (line: JournalLine, date: Date, number: Int)? in
            guard let entry = line.entry, entry.status == .posted else { return nil }
            let cleared = line.reconciliationID
            guard cleared == id || (cleared == nil && entry.date <= limit) else { return nil }
            return (line, entry.date, entry.number)
        }
        .sorted { ($0.date, $0.number) < ($1.date, $1.number) }
        .map(\.line)
    }

    /// Las que conviene marcar de entrada: las emparejadas con un movimiento del banco de hasta la fecha del extracto.
    public func suggestedClearedLines(_ reconciliation: Reconciliation, calendar: Calendar = .current) throws -> [JournalLine] {
        guard try account(id: reconciliation.accountID) != nil else { return [] }
        let fromBank = try bankMatchedLineIDs(reconciliation, calendar: calendar)
        return try reconciliationLines(reconciliation, calendar: calendar).filter { $0.reconciliationID == nil && fromBank.contains($0.id) }
    }

    /// Líneas de la cuenta emparejadas con un movimiento del banco de hasta la fecha del extracto: las que
    /// `suggestedClearedLines` propone mientras no estén marcadas. La pantalla las guarda para no volver a recorrer la
    /// cuenta al marcar.
    public func bankMatchedLineIDs(_ reconciliation: Reconciliation, calendar: Calendar = .current) throws -> Set<UUID> {
        let limit = Self.endOfDay(reconciliation.statementDate, calendar)
        let accountID: UUID? = reconciliation.accountID
        return Set(try fetch(BankTransaction.self, #Predicate { $0.accountID == accountID && $0.matchedLineID != nil })
            .filter { $0.date <= limit }.compactMap(\.matchedLineID))
    }

    /// Marca (o desmarca) líneas en una conciliación abierta.
    public func setCleared(_ lines: [JournalLine], _ cleared: Bool, in reconciliation: Reconciliation) throws {
        try ensureOpen(reconciliation)
        let now = Date()
        for line in lines {
            guard line.account?.id == reconciliation.accountID else {
                throw BookkeepingError.invalidState(String(localized: "La línea no es de la cuenta que se concilia."))
            }
            if cleared {
                guard line.reconciliationID == nil || line.reconciliationID == reconciliation.id else {
                    throw BookkeepingError.invalidState(String(localized: "La línea ya está conciliada en otra conciliación."))
                }
                line.reconciliationID = reconciliation.id
                line.clearedAt = now
            } else if line.reconciliationID == reconciliation.id {
                line.reconciliationID = nil
                line.clearedAt = nil
            }
        }
        try saveOrRollback()
    }

    /// Estado de las conciliaciones a una fecha, para el paquete del contador (QA Hudson, H19). Cuentas: las de banco y
    /// tarjeta sin archivar y cualquier otra que tenga conciliaciones. Sin conciliar: las líneas contabilizadas hasta la
    /// fecha que no quedaron marcadas en una conciliación terminada con extracto hasta esa fecha.
    public func reconciliationReport(from: Date, to: Date, calendar: Calendar = .current) throws -> ReconciliationReport {
        let limit = Self.endOfDay(to, calendar)
        let start = calendar.startOfDay(for: from)
        let all = try reconciliations()
        let reconciledIDs = Set(all.map(\.accountID))
        let accounts = try fetch(Account.self)
            .filter { account in
                (!account.isArchived && [.bank, .creditCard].contains(account.subtype)) || reconciledIDs.contains(account.id)
            }
            .sorted { ($0.code, $0.name) < ($1.code, $1.name) }
        var rows: [ReconciliationReport.AccountRow] = []
        var completed: [ReconciliationReport.Completed] = []
        var uncleared: [ReconciliationReport.Uncleared] = []
        for account in accounts {
            let mine = all.filter { $0.accountID == account.id }
            let done = mine.filter { $0.isCompleted && $0.statementDate <= limit }
            let doneIDs = Set(done.map(\.id))
            let last = done.max { $0.statementDate < $1.statementDate }
            var book: Int64 = 0
            var pending: [ReconciliationReport.Uncleared] = []
            for line in account.lines ?? [] {
                guard let entry = line.entry, entry.status == .posted, entry.date <= limit else { continue }
                let effect = account.type.naturalBalance(debit: line.ledgerDebit, credit: line.ledgerCredit)
                book = book.saturatingAdding(effect)
                if line.reconciliationID.map({ !doneIDs.contains($0) }) ?? true {
                    pending.append(.init(code: account.code, name: account.name, date: entry.date, entryNumber: entry.number,
                                         memo: entry.memo, amount: effect))
                }
            }
            pending.sort { ($0.date, $0.entryNumber) < ($1.date, $1.entryNumber) }
            rows.append(.init(code: account.code, name: account.name, lastStatementDate: last?.statementDate,
                              lastStatementBalance: last?.statementEndingBalance, bookBalance: book, unclearedCount: pending.count,
                              unclearedTotal: pending.reduce(Int64(0)) { $0.saturatingAdding($1.amount) }, inProgress: mine.contains { !$0.isCompleted }))
            uncleared += pending
            for item in done.filter({ $0.statementDate >= start }).sorted(by: { $0.statementDate < $1.statementDate }) {
                let count = (account.lines ?? []).filter { $0.reconciliationID == item.id }.count
                completed.append(.init(code: account.code, name: account.name, statementDate: item.statementDate,
                                       beginningBalance: item.beginningBalance, endingBalance: item.statementEndingBalance,
                                       clearedCount: count, closedAt: item.closedAt))
            }
        }
        return ReconciliationReport(from: from, asOf: to, accounts: rows, completed: completed, uncleared: uncleared)
    }

    /// Saldo inicial, marcadas y diferencia.
    public func summary(of reconciliation: Reconciliation) throws -> ReconciliationSummary {
        guard let account = try account(id: reconciliation.accountID) else { throw BookkeepingError.unknownAccount }
        let cleared = (account.lines ?? []).filter { $0.reconciliationID == reconciliation.id }
        var summary = ReconciliationSummary(beginningBalance: reconciliation.beginningBalance,
                                            statementEndingBalance: reconciliation.statementEndingBalance,
                                            clearedIncreases: 0, clearedDecreases: 0, clearedCount: cleared.count)
        for line in cleared {
            let effect = account.type.naturalBalance(debit: line.ledgerDebit, credit: line.ledgerCredit)
            if effect >= 0 { summary.clearedIncreases = summary.clearedIncreases.saturatingAdding(effect) }
            else { summary.clearedDecreases = summary.clearedDecreases.saturatingSubtracting(effect) }
        }
        return summary
    }

    /// Termina la conciliación: solo si la diferencia es 0.
    public func completeReconciliation(_ reconciliation: Reconciliation) throws {
        try ensureOpen(reconciliation)
        let summary = try summary(of: reconciliation)
        guard summary.isBalanced else {
            throw BookkeepingError.invalidState(String(localized: "La conciliación no cuadra: faltan \(AuditFormat.money(summary.difference))."))
        }
        reconciliation.status = .completed
        reconciliation.closedAt = Date()
        audit("Reconciliation", reconciliation.id, "complete", String(localized: "Conciliación terminada al \(AuditFormat.day(reconciliation.statementDate))"))
        try saveOrRollback()
    }

    /// Reabre la última conciliación terminada de su cuenta (para corregirla). Sus líneas siguen marcadas.
    public func reopenReconciliation(_ reconciliation: Reconciliation) throws {
        guard reconciliation.isCompleted else { return }
        guard let account = try account(id: reconciliation.accountID),
              try lastCompletedReconciliation(for: account)?.id == reconciliation.id, try openReconciliation(for: account) == nil else {
            throw BookkeepingError.invalidState(String(localized: "Solo se reabre la última conciliación de la cuenta, y si no hay otra abierta."))
        }
        reconciliation.status = .inProgress
        reconciliation.closedAt = nil
        audit("Reconciliation", reconciliation.id, "reopen", String(localized: "Conciliación reabierta"))
        try saveOrRollback()
    }

    /// Descarta una conciliación abierta: desmarca sus líneas y la borra.
    public func cancelReconciliation(_ reconciliation: Reconciliation) throws {
        try ensureOpen(reconciliation)
        if let account = try account(id: reconciliation.accountID) {
            for line in account.lines ?? [] where line.reconciliationID == reconciliation.id {
                line.reconciliationID = nil
                line.clearedAt = nil
            }
        }
        var changes = AuditChanges()
        changes.value(String(localized: "Fecha del extracto"), AuditChanges.day(reconciliation.statementDate))
        changes.value(String(localized: "Saldo final del extracto"), money: reconciliation.statementEndingBalance)
        audit("Reconciliation", reconciliation.id, "cancel", String(localized: "Conciliación descartada"), changes: changes)
        context.delete(reconciliation)
        try saveOrRollback()
    }

    /// El asiento tiene alguna línea de una conciliación **terminada** (cambiarlo descuadra esa conciliación).
    public func hasReconciledLines(_ entry: JournalEntry) throws -> Bool {
        let ids = Set((entry.lines ?? []).compactMap(\.reconciliationID))
        guard !ids.isEmpty else { return false }
        let completed = ReconciliationStatus.completed.rawValue
        return try fetch(Reconciliation.self, #Predicate { $0.statusRaw == completed }).contains { ids.contains($0.id) }
    }

    /// La línea está en una conciliación terminada.
    public func isReconciled(_ line: JournalLine) throws -> Bool {
        guard let id = line.reconciliationID else { return false }
        return try fetch(Reconciliation.self, #Predicate { $0.id == id }, limit: 1).first?.isCompleted ?? false
    }

    private func ensureOpen(_ reconciliation: Reconciliation) throws {
        guard !reconciliation.isCompleted else {
            throw BookkeepingError.invalidState(String(localized: "La conciliación ya está terminada."))
        }
    }
}
