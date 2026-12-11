import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// «Traer desde» adelantado (decisión del usuario, 11-dic): lo que el banco dejó por revisar antes de la fecha nueva se
/// quita. Lo revisado, lo excluido, lo de un archivo y lo de otro banco se quedan; si la fecha vuelve atrás, vuelve a
/// entrar con el historial.
@MainActor
extension PlaidSyncTests {

    func externalIDs(_ account: Account) throws -> Set<String> {
        Set(try books.bankTransactions(account: account).map(\.externalID))
    }

    @Test("«Traer desde» adelantado: se quitan los por revisar de este banco anteriores a la fecha nueva")
    func advancingImportStartDropsPending() throws {
        let checking = try account("1010")
        // Un archivo de antes, más atrás que todo: se queda aunque siga por revisar.
        try books.importStatementLines([BankStatementLine(date: day(-25), amount: -999, details: "ARCHIVO", externalID: "csv1")],
                                       source: .csv, into: checking)
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-30))
        let all = [transaction("p1", -20, -1_000), transaction("p2", -15, -2_000), transaction("p3", -12, -3_000),
                   transaction("p4", -10, -4_000), transaction("p5", -1, -5_000)]
        #expect(try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: all), to: connection, now: today).added == 5)
        let inbox = try books.bankTransactions(account: checking)
        try books.categorize(try #require(inbox.first { $0.externalID == "p2" }), as: account("6100"))   // revisado
        try books.ignore(try #require(inbox.first { $0.externalID == "p3" }), reason: "Personal")          // excluido

        // Del 30 al 10: se va p1 (por revisar, día -20); p4 es justo del día -10 y se queda.
        #expect(try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-10)) == 1)
        #expect(try externalIDs(checking) == ["csv1", "p2", "p3", "p4", "p5"])
        #expect(try feed("a-che").importFrom == day(-10))
        #expect(try books.auditLog().contains { $0.action == "dropBefore" })

        // La misma fecha otra vez, o la misma cuenta con una fecha anterior: no quita nada.
        #expect(try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-10)) == 0)
        #expect(try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-30)) == 0)
        #expect(try externalIDs(checking) == ["csv1", "p2", "p3", "p4", "p5"])

        // Con la fecha de vuelta atrás, el historial que se vuelve a pedir trae otra vez p1 y nada se repite.
        let again = try books.applyPlaidSync(PlaidSyncPage(turn: "t2", added: all), to: connection, now: today)
        #expect(again.added == 1)
        #expect(try externalIDs(checking) == ["csv1", "p1", "p2", "p3", "p4", "p5"])
    }

    @Test("«Traer desde» adelantado: llevar el banco a otra cuenta o dejarlo fuera no quita nada")
    func changingAccountDoesNotDrop() throws {
        let checking = try account("1010")
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-30))
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [transaction("p1", -20, -1_000), transaction("p2", -2, -2_000)]),
                                 to: connection, now: today)
        #expect(try books.setBankFeed(feed("a-che"), account: nil, importFrom: day(-5)) == 0)
        #expect(try externalIDs(checking) == ["p1", "p2"])
    }

    @Test("«Traer desde» adelantado: lo que trajo otro banco antes a la misma cuenta se queda")
    func advancingKeepsOtherBank() throws {
        let (_, _, checking, newFeed) = try reconnectToSameAccount(lastOld: -20)
        #expect(newFeed.importFrom == day(-20))
        #expect(try books.setBankFeed(newFeed, account: checking, importFrom: day(-10)) == 0)
        #expect(try externalIDs(checking) == ["p-old-0"])
    }

    @Test("«Traer desde» adelantado: también se van los saltados por repetidos de esos días")
    func advancingDropsOverlapSkipped() throws {
        let (connection, checking) = try skippedUber()
        #expect(try skipped(connection).map(\.externalID) == ["p-uber"])
        #expect(try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-2)) == 0)
        #expect(try skipped(connection).isEmpty)
        #expect(try overlapMarks().isEmpty)
        #expect(try externalIDs(checking) == ["csv1"])
    }
}
