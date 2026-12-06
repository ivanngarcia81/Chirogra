import Foundation
import SwiftData

// MARK: - Extractos en PDF (1.5, canvas «Chirogra — 1.5», página 3)
//
// El extracto de un mes de una cuenta: el que se baja del banco conectado al conciliar (Plaid) o el PDF que la persona
// adjunta (el banco no los da, o la cuenta entra por archivo). Queda en los libros (`BankStatementDocument`, el PDF con
// `externalStorage`, por iCloud como lo demás), en la conciliación de ese mes y en el paquete del contador. Uno por
// cuenta y mes: el nuevo sustituye al anterior.

extension Bookkeeper {

    /// Los extractos de una cuenta, el más reciente primero.
    public func bankStatements(accountID: UUID) throws -> [BankStatementDocument] {
        let id: UUID? = accountID
        return try fetch(BankStatementDocument.self, #Predicate { $0.accountID == id },
                         sortBy: [SortDescriptor(\.periodEnd, order: .reverse)])
    }

    /// El extracto de la cuenta del mes de `periodEnd` (el cierre de la conciliación), si hay.
    public func bankStatement(accountID: UUID, periodEnd: Date, calendar: Calendar = .current) throws -> BankStatementDocument? {
        try bankStatements(accountID: accountID).first { calendar.isDate($0.periodEnd, equalTo: periodEnd, toGranularity: .month) }
    }

    /// Guarda el PDF del extracto de una cuenta y un mes (del banco, con su `statement_id` de Plaid, o adjuntado, sin
    /// él). Sustituye al que ya hubiera de esa cuenta y ese mes.
    @discardableResult
    public func saveBankStatement(accountID: UUID, feedID: UUID? = nil, plaidStatementID: String = "", periodEnd: Date,
                                  filename: String, data: Data, calendar: Calendar = .current) throws -> BankStatementDocument {
        guard !data.isEmpty else { throw BankStatementPDFError.empty }
        for old in try bankStatements(accountID: accountID)
        where calendar.isDate(old.periodEnd, equalTo: periodEnd, toGranularity: .month) {
            context.delete(old)
        }
        let document = BankStatementDocument(plaidStatementID: plaidStatementID, periodEnd: periodEnd, filename: filename)
        document.accountID = accountID
        document.feedID = feedID
        document.periodStart = calendar.dateInterval(of: .month, for: periodEnd)?.start
        document.data = data
        insert(document)
        try saveOrRollback()
        return document
    }

    public func deleteBankStatement(_ document: BankStatementDocument) throws {
        context.delete(document)
        try saveOrRollback()
    }

    /// Los extractos con cierre dentro del periodo, de todas las cuentas (para el paquete del contador).
    public func bankStatements(from: Date, to: Date) throws -> [BankStatementDocument] {
        try fetch(BankStatementDocument.self, #Predicate { $0.periodEnd >= from && $0.periodEnd <= to },
                  sortBy: [SortDescriptor(\.periodEnd)])
            .filter { ($0.data?.isEmpty == false) }
    }
}

public enum BankStatementPDFError: LocalizedError {
    case empty

    public var errorDescription: String? {
        switch self {
        case .empty: String(localized: "El archivo del extracto está vacío.")
        }
    }
}
