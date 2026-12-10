import ChirograCore
import ChirograData
import Foundation
import SwiftData
import Testing
@testable import ChirograUI

/// Revisión 3 (9-dic): lo de las pantallas del banco que se puede probar sin ellas.
@MainActor
@Suite("Banco: revisión 3")
struct Rev3PlaidScreenTests {
    let container: ModelContainer
    let books: Bookkeeper
    let today = Calendar.current.startOfDay(for: Date())

    init() throws {
        container = try ChirograStore.makeContainer(inMemory: true)
        books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Sparkle Cleaning LLC", entityType: .llc, state: "TX",
                                   locale: Locale(identifier: "es_US"))
    }

    func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: today)! }

    func plaidDate(_ offset: Int) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: day(offset))
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    @Test("Volver a elegir en el detalle la cuenta a la que ya va no adelanta «Traer desde» hasta hoy")
    func repickSameAccountKeepsDate() throws {
        let checking = try #require(try books.accounts().first { $0.code == "1010" })
        let savings = try #require(try books.accounts().first { $0.subtype == .bank && $0.id != checking.id })
        let connection = try books.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-1", institution: "Banco"),
            accounts: [PlaidAccount(id: "a-che", name: "Checking", mask: "0000", type: "depository", subtype: "checking", current: 0)]),
            now: today)
        let feed = try #require(try books.bankFeeds(of: connection).first)
        try books.setBankFeed(feed, account: checking, importFrom: day(-60))
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            PlaidTransaction(id: "p1", accountID: "a-che", date: plaidDate(-1), amount: -900, name: "Pago"),
        ]), to: connection, now: today)

        let model = BankFeedChoices(connection: connection, autosave: true)
        model.load(books: books, isNew: false)
        model.pick(.account(checking.id), for: feed, books: books)
        #expect(model.dates[feed.id] == day(-60))
        #expect(feed.importFrom == day(-60))
        // Otra cuenta y de vuelta: se sugiere otra vez, sin contar lo que trajo este banco (el 1 de enero, no hoy; lo
        // que ya trajo no se repite: mismo id).
        model.pick(.account(savings.id), for: feed, books: books)
        model.pick(.account(checking.id), for: feed, books: books)
        #expect(feed.importFrom == Calendar.current.dateInterval(of: .year, for: today)!.start)
    }

    @Test("Los libros de un extracto son los de la empresa de su cuenta, aunque esté abierta otra")
    func statementBooksPinnedToAccountCompany() throws {
        let checking = try #require(try books.accounts().first { $0.code == "1010" })
        let other = UUID()
        let pinned = BankFeedSync.pinned(books.forCompany(other), to: checking)
        #expect(pinned.companyID == checking.companyID)
    }

    @Test("Los topes de extractos tienen su propio texto, sin «prueba otra vez en unos minutos»")
    func limitTexts() {
        // Revisión 5: el tope por persona es del último mes (31 días, ya no de hoy) y el del banco cuenta lo mismo.
        let monthly = BankText.message(for: BankServerError.monthlyLimit)
        #expect(monthly.contains("el último mes"))
        #expect(!monthly.contains("unos minutos"))
        let perBank = BankText.message(for: BankServerError.statementsLimit)
        #expect(perBank.contains("el último mes"))
        #expect(perBank != BankText.message(for: BankServerError.server))
    }
}
