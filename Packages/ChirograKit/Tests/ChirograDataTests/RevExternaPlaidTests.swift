import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// Revisión externa (10-dic): en el traslape al reconectar, con más movimientos del mismo día e importe que los que ya
/// estaban, no entran los que más se parecen por nombre a los de antes (antes eran los primeros que llegaban). (3): lo
/// saltado se ve en su banco y se puede traer a «Por revisar».
@MainActor
extension PlaidSyncTests {

    func details(_ account: Account, day offset: Int) throws -> [String] {
        try books.bankTransactions(account: account).filter { $0.date == day(offset) }.map(\.details).sorted()
    }

    @Test("Revisión externa: mismo día e importe, otro comercio: entra el que faltaba, venga primero o después",
          arguments: [false, true])
    func overlapPrefersSameName(amazonFirst: Bool) throws {
        // El banco viejo trajo «Pago» de $25 el día -3; después, ese día, se asentó «Amazon» de $25.
        let (_, new, checking, _) = try reconnectToSameAccount(lastOld: -3, oldAmounts: [-2_500])
        let amazon = newLine("q-amazon", -3, -2_500, "Amazon")
        let pago = newLine("q-pago", -3, -2_500, "Pago")
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: amazonFirst ? [amazon, pago] : [pago, amazon]),
                                               to: new, now: today)
        #expect(summary.added == 1)
        #expect(summary.duplicates == 1)
        #expect(try details(checking, day: -3) == ["Amazon", "Pago"])
    }

    @Test("Revisión externa: un archivo con la descripción larga del banco se empareja con el nombre corto de Plaid")
    func overlapMatchesFileDescription() throws {
        let checking = try account("1010")
        try books.importStatementLines([
            BankStatementLine(date: day(-4), amount: -4_310, details: "POS PURCHASE SHELL OIL 57444", externalID: "csv1"),
        ], source: .csv, into: checking)
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-4))
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            transaction("p-amazon", -4, -4_310, "Amazon"), transaction("p-shell", -4, -4_310, "Shell"),
        ]), to: connection, now: today)
        #expect(summary.added == 1)
        #expect(try details(checking, day: -4) == ["Amazon", "POS PURCHASE SHELL OIL 57444"])
    }

    @Test("Revisión externa: sin ningún nombre parecido, no entran los primeros (como antes) y el recuento cuadra")
    func overlapWithoutNamesKeepsOrder() throws {
        let (_, new, checking, _) = try reconnectToSameAccount(lastOld: -3, oldAmounts: [-2_500, -2_500])
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            newLine("x1", -3, -2_500, "Uno"), newLine("x2", -3, -2_500, "Dos"), newLine("x3", -3, -2_500, "Tres"),
        ]), to: new, now: today)
        #expect(summary.added == 1)
        #expect(summary.duplicates == 2)
        #expect(try details(checking, day: -3) == ["Pago", "Pago", "Tres"])
    }

    @Test("Revisión externa: lo que llega en otra vuelta solo ocupa el sitio que queda")
    func overlapAcrossPagesWithNames() throws {
        let (_, new, checking, _) = try reconnectToSameAccount(lastOld: -3, oldAmounts: [-2_500])
        let first = try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [newLine("q-pago", -3, -2_500, "Pago")]),
                                             to: new, now: today)
        #expect(first.added == 0)
        let second = try books.applyPlaidSync(PlaidSyncPage(turn: "2", added: [newLine("q-amazon", -3, -2_500, "Amazon")]),
                                              to: new, now: today)
        #expect(second.added == 1)
        #expect(try details(checking, day: -3) == ["Amazon", "Pago"])
    }

    func overlapMarks() throws -> [BankTransaction] {
        try container.mainContext.fetch(FetchDescriptor<BankTransaction>()).filter(\.isOverlapMark)
    }

    @Test("Revisión externa (2): si el que faltaba llega primero y el que estaba en otra vuelta, entra el que faltaba")
    func overlapAcrossPagesWrongFirst() throws {
        let (_, new, checking, _) = try reconnectToSameAccount(lastOld: -3, oldAmounts: [-2_500])
        let amazon = PlaidTransaction(id: "q-amazon", accountID: "b-che", date: plaidDate(-3), amount: -2_500, name: "Amazon",
                                      merchant: "Amazon", logoURL: "https://logos/amazon.png", category: "GENERAL_MERCHANDISE")
        let first = try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [amazon]), to: new, now: today)
        #expect(first.added == 0)        // solo hay un sitio y nada mejor todavía: se salta
        let pago = newLine("q-pago", -3, -2_500, "Pago")
        let second = try books.applyPlaidSync(PlaidSyncPage(turn: "2", added: [pago]), to: new, now: today)
        #expect(second.added == 1)       // «Amazon», que vuelve a entrar
        #expect(second.duplicates == 1)  // «Pago», que ya estaba
        #expect(try details(checking, day: -3) == ["Amazon", "Pago"])
        let back = try #require(try books.bankTransactions(account: checking).first { $0.externalID == "q-amazon" })
        #expect(back.status == .toReview)
        #expect(back.payee == "Amazon")
        #expect(back.merchantLogoURL == "https://logos/amazon.png")
        #expect(back.merchantCategory == "GENERAL_MERCHANDISE")
        #expect(try overlapMarks().map(\.externalID) == ["q-pago"])

        // Si las dos vueltas vuelven a llegar (el turno no se confirmó), nada cambia.
        for page in [PlaidSyncPage(turn: "1", added: [amazon]), PlaidSyncPage(turn: "2", added: [pago])] {
            #expect(try books.applyPlaidSync(page, to: new, now: today).added == 0)
        }
        #expect(try details(checking, day: -3) == ["Amazon", "Pago"])
        #expect(try overlapMarks().map(\.externalID) == ["q-pago"])
    }

    @Test("Revisión externa (2): sin nombres parecidos, lo saltado en una vuelta se queda saltado (como antes)")
    func overlapAcrossPagesWithoutNamesKeepsMark() throws {
        let (_, new, checking, _) = try reconnectToSameAccount(lastOld: -3, oldAmounts: [-2_500])
        try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [newLine("x1", -3, -2_500, "Uno")]), to: new, now: today)
        let second = try books.applyPlaidSync(PlaidSyncPage(turn: "2", added: [newLine("x2", -3, -2_500, "Dos")]), to: new, now: today)
        #expect(second.added == 1)
        #expect(try details(checking, day: -3) == ["Dos", "Pago"])
        #expect(try overlapMarks().map(\.externalID) == ["x1"])
    }

    @Test("Revisión externa (2): dos de la otra fuente y tres vueltas: al final faltan justo los que no estaban")
    func overlapAcrossThreePages() throws {
        // La otra fuente: «Pago» y «Shell» de $25 el día -3. El banco nuevo trae «Amazon», «Shell» y «Pago», uno por vuelta.
        let checking = try account("1010")
        try books.importStatementLines([
            BankStatementLine(date: day(-3), amount: -2_500, details: "Pago", externalID: "csv1"),
            BankStatementLine(date: day(-3), amount: -2_500, details: "POS SHELL OIL", externalID: "csv2"),
        ], source: .csv, into: checking)
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-3))
        for (turn, name) in [("1", "Amazon"), ("2", "Shell"), ("3", "Pago")] {
            try books.applyPlaidSync(PlaidSyncPage(turn: turn, added: [transaction("p-\(name)", -3, -2_500, name)]),
                                     to: connection, now: today)
        }
        #expect(try details(checking, day: -3) == ["Amazon", "POS SHELL OIL", "Pago"])
        #expect(Set(try overlapMarks().map(\.externalID)) == ["p-Shell", "p-Pago"])
    }

    // MARK: Revisión externa (3): «Saltados por repetidos»

    /// Lo que el banco se saltó por repetido, como lo ve la pantalla del banco.
    func skipped(_ connection: BankConnection) throws -> [BankTransaction] {
        BankFeedRules.overlapSkipped(of: connection, feeds: try books.bankFeeds(),
                                     connections: try books.bankConnections(includeDisconnected: true), marks: try overlapMarks())
    }

    /// Un archivo trajo «Starbucks» de $5 el día -3 y el banco, conectado desde ese día, trae solo «Uber» de $5 ese día:
    /// se salta, aunque no estaba.
    func skippedUber() throws -> (connection: BankConnection, checking: Account) {
        let checking = try account("1010")
        try books.importStatementLines([BankStatementLine(date: day(-3), amount: -500, details: "STARBUCKS 0123", externalID: "csv1")],
                                       source: .csv, into: checking)
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-3))
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [transaction("p-uber", -3, -500, "Uber")]),
                                               to: connection, now: today)
        #expect(summary.added == 0)
        #expect(try details(checking, day: -3) == ["STARBUCKS 0123"])
        return (connection, checking)
    }

    @Test("Revisión externa (3): lo saltado por repetido se ve en su banco y se trae a «Por revisar» con sus reglas")
    func overlapSkippedCanBeRestored() throws {
        let (connection, checking) = try skippedUber()
        let expense = try #require(try books.accounts().first { $0.subtype == .operatingExpense })
        try books.saveBankRule(BankRuleInput(name: "Uber", matchText: "Uber", amountSign: .outflow, targetAccountID: expense.id))
        let mark = try #require(try skipped(connection).first)
        #expect(try skipped(connection).map(\.externalID) == ["p-uber"])
        #expect(try books.bankInbox().map(\.externalID) == ["csv1"])

        let restored = try #require(try books.restoreOverlapSkipped(mark))
        #expect(restored.accountID == checking.id)
        #expect(restored.status == .toReview)
        #expect(restored.source == .plaid)
        #expect(restored.externalID == "p-uber")
        #expect(restored.categoryAccountID == expense.id)          // la regla lo propone, como a uno que llega del banco
        #expect(try details(checking, day: -3) == ["STARBUCKS 0123", "Uber"])
        #expect(Set(try books.bankInbox().map(\.externalID)) == ["csv1", "p-uber"])
        #expect(try overlapMarks().isEmpty)
        #expect(try skipped(connection).isEmpty)
        #expect(try books.auditLog().contains { $0.action == "restoreOverlap" })

        // Si el banco lo vuelve a mandar (el turno no se confirmó), no se repite.
        let again = try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [transaction("p-uber", -3, -500, "Uber")]),
                                             to: connection, now: today)
        #expect(again.added == 0)
        // Y si después llega el «Starbucks» del banco, sigue sin repetirse el del archivo.
        let starbucks = try books.applyPlaidSync(PlaidSyncPage(turn: "2", added: [transaction("p-sbux", -3, -500, "Starbucks")]),
                                                 to: connection, now: today)
        #expect(starbucks.added == 0)
        #expect(try details(checking, day: -3) == ["STARBUCKS 0123", "Uber"])
        #expect(try skipped(connection).map(\.externalID) == ["p-sbux"])
    }

    @Test("Revisión externa (3): cada banco ve solo lo que se saltó él, y uno ya en la cuenta no se repite al traerlo")
    func overlapSkippedPerConnectionAndNoDuplicate() throws {
        let (old, new, checking, _) = try reconnectToSameAccount(lastOld: -3, oldAmounts: [-2_500])
        // `connect()` y el nuevo se crean con `now: today` (medianoche): se pone una hora distinta a cada uno.
        old.connectedAt = day(-1)
        new.connectedAt = today
        try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [newLine("q-pago", -3, -2_500, "Pago")]), to: new, now: today)
        #expect(try skipped(old).isEmpty)
        let mark = try #require(try skipped(new).first)
        #expect(mark.externalID == "q-pago")

        // Otro aparato hizo el mismo apunte: se ve uno y al traerlo se borran los dos.
        let copy = BankTransaction(accountID: nil, date: mark.date, amount: mark.amount, details: mark.details,
                                   externalID: mark.externalID, source: .plaid)
        copy.status = .ignored
        copy.ignoreReason = Bookkeeper.overlapReason
        copy.categoryAccountID = checking.id
        copy.companyID = mark.companyID
        container.mainContext.insert(copy)
        try container.mainContext.save()
        #expect(try overlapMarks().count == 2)
        #expect(try skipped(new).count == 1)

        // La cuenta ya tiene ese mismo movimiento del banco (llegó por otro camino): solo se borran los apuntes.
        try books.importStatementLines([BankStatementLine(date: day(-3), amount: -2_500, details: "Pago", externalID: "q-pago")],
                                       source: .plaid, into: checking)
        let before = try books.bankTransactions(account: checking).count
        #expect(try books.restoreOverlapSkipped(mark) == nil)
        #expect(try books.bankTransactions(account: checking).count == before)
        #expect(try overlapMarks().isEmpty)
        #expect(try skipped(new).isEmpty)
    }

    @Test("Revisión externa (3): traer uno que ya no es un apunte del traslape da un error y no cambia nada")
    func restoreRejectsNormalTransaction() throws {
        let (_, checking) = try skippedUber()
        let normal = try #require(try books.bankTransactions(account: checking).first)
        #expect(throws: BookkeepingError.self) { try books.restoreOverlapSkipped(normal) }
        #expect(try details(checking, day: -3) == ["STARBUCKS 0123"])
        #expect(try overlapMarks().count == 1)
    }

    @Test("Revisión externa: las palabras del traslape, sin mayúsculas, acentos ni números sueltos; el cheque aparte")
    func overlapWordsNormalize() {
        #expect(Bookkeeper.overlapWords("Café TOSTADO 063015", "SF**POOL**", check: "") == ["cafe", "tostado", "pool"])
        #expect(Bookkeeper.overlapWords("Cheque", check: " 1043 ") == ["cheque", "#1043"])
        #expect(Bookkeeper.overlapWords("", "a b 12", check: "").isEmpty)
    }
}
