import ChirograCore
import ChirograData
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import ChirograUI

/// Revisión externa (3), punto 5: la bandeja del iPad y del Mac pide a la base solo los movimientos del filtro y la
/// cuenta elegidos (`BankInboxFilter.predicate`), y los cuenta sin traerlos. Da lo mismo que leerlos todos y filtrar en
/// memoria, como antes.
@MainActor
@Suite("Bandeja del banco: la consulta del filtro y la cuenta")
struct BankInboxQueryTests {
    let container = SampleData.makeContainer()
    var books: Bookkeeper { Bookkeeper(context: container.mainContext) }

    func account(_ code: String) throws -> Account { try #require(try books.accounts().first { $0.code == code }) }

    /// Los datos de ejemplo y, además, movimientos en el ahorro y la tarjeta (con fechas distintas, para que el orden no
    /// dependa de empates), algunos excluidos o categorizados y un apunte del traslape (sin cuenta).
    func addMore() throws {
        let start = Calendar.current.date(byAdding: .day, value: -200, to: .now)!
        func day(_ n: Int) -> Date { Calendar.current.date(byAdding: .day, value: n, to: start)! }
        for (k, (code, count)) in [("1020", 7), ("2100", 5), ("1010", 6)].enumerated() {
            let lines = (0..<count).map { i in
                BankStatementLine(date: day(i * 3 + k), amount: -Int64(1_000 + i * 11), details: "MOV \(code) \(i)",
                                  externalID: "q-\(code)-\(i)")
            }
            try books.importStatementLines(lines, source: .ofx, into: try account(code), applyRules: false)
        }
        let added = try books.bankTransactions().filter { $0.externalID.hasPrefix("q-") }
        try books.ignore(try #require(added.first { $0.externalID == "q-1020-1" }), reason: "Prueba")
        try books.ignore(try #require(added.first { $0.externalID == "q-2100-2" }))
        try books.categorize(try #require(added.first { $0.externalID == "q-1020-3" }), as: try account("6500"))
        try books.categorize(try #require(added.first { $0.externalID == "q-1010-4" }), as: try account("6500"))
        try #require(added.first { $0.externalID == "q-2100-4" }).accountID = nil
        try container.mainContext.save()
    }

    @Test("Cada filtro y cuenta: los mismos movimientos, en el mismo orden, y los mismos recuentos")
    func sameAsInMemory() throws {
        try addMore()
        let everything = try books.fetch(BankTransaction.self, sortBy: BankInboxFilter.sort)
        #expect(everything.contains { $0.isOverlapMark })
        let accounts: [UUID?] = [nil] + (try ["1010", "1020", "2100"].map { try account($0).id })
        for accountID in accounts {
            let inAccount = everything.filter { !$0.isOverlapMark && (accountID == nil || $0.accountID == accountID) }
            for filter in BankInboxFilter.allCases {
                let before = inAccount.filter { filter.matches($0) }
                let now = try books.fetch(BankTransaction.self, filter.predicate(accountID: accountID), sortBy: BankInboxFilter.sort)
                #expect(now.map(\.id) == before.map(\.id), "\(filter) en \(String(describing: accountID))")
                #expect(try books.count(BankTransaction.self, filter.predicate(accountID: accountID)) == before.count)
            }
            #expect(try books.count(BankTransaction.self, BankInboxFilter.anyStatus(accountID: accountID)) == inAccount.count)
        }
        // Que la prueba no pase en vacío: hay de los tres filtros en todas las cuentas juntas.
        for filter in BankInboxFilter.allCases {
            #expect(try books.count(BankTransaction.self, filter.predicate()) > 0, "\(filter)")
        }
    }

    func render<V: View>(_ view: V) -> Bool {
        ImageRenderer(content: view.environment(\.macReportInspectorEnabled, false).modelContainer(container)
            .frame(width: 1_000, height: 800)).nsImage != nil
    }

    @Test func iPadColumn() throws {
        try addMore()
        #expect(render(NavigationStack { BankInboxMasterList(selection: .constant(nil)) }))
    }

    #if os(macOS)
    @Test func macTable() throws {
        try addMore()
        #expect(render(NavigationStack { BankInboxTablePage(selection: .constant(nil)) }))
    }
    #endif
}
