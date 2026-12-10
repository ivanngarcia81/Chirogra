import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// Revisión externa (10-dic): en el traslape al reconectar, con más movimientos del mismo día e importe que los que ya
/// estaban, no entran los que más se parecen por nombre a los de antes (antes eran los primeros que llegaban).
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

    @Test("Revisión externa: las palabras del traslape, sin mayúsculas, acentos ni números sueltos; el cheque aparte")
    func overlapWordsNormalize() {
        #expect(Bookkeeper.overlapWords("Café TOSTADO 063015", "SF**POOL**", check: "") == ["cafe", "tostado", "pool"])
        #expect(Bookkeeper.overlapWords("Cheque", check: " 1043 ") == ["cheque", "#1043"])
        #expect(Bookkeeper.overlapWords("", "a b 12", check: "").isEmpty)
    }
}
