import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// 1.5: el banco con Plaid en los libros (docs/PLAN-1.5.md). El servidor solo pasa lo nuevo; aquí se prueba que entra
/// como un extracto más, sin repetir, respetando «Traer desde», y que lo corregido o quitado por el banco solo cambia
/// mientras sigue por revisar.
@MainActor
@Suite("Banco con Plaid")
struct PlaidSyncTests {
    let container: ModelContainer
    let books: Bookkeeper
    let calendar = Calendar.current
    let today = Calendar.current.startOfDay(for: Date())

    init() throws {
        container = try ChirograStore.makeContainer(inMemory: true)
        books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Sparkle Cleaning LLC", entityType: .llc, state: "TX",
                                   locale: Locale(identifier: "es_US"))
    }

    func account(_ code: String) throws -> Account {
        try #require(try books.accounts().first { $0.code == code })
    }

    func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }

    /// «AAAA-MM-DD» de `day(offset)`.
    func plaidDate(_ offset: Int) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day(offset))
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    func connect() throws -> BankConnection {
        try books.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-1", institution: "First Platypus Bank"),
            accounts: [
                PlaidAccount(id: "a-che", name: "Plaid Checking", mask: "0000", type: "depository", subtype: "checking", current: 11_000),
                PlaidAccount(id: "a-tdc", name: "Plaid Credit Card", mask: "3333", type: "credit", subtype: "credit card", current: 41_000),
            ]), now: today)
    }

    func feed(_ plaidID: String) throws -> BankFeed {
        try #require(try books.bankFeeds().first { $0.plaidAccountID == plaidID })
    }

    func transaction(_ id: String, account: String = "a-che", _ offset: Int, _ amount: Int64, _ name: String = "Pago") -> PlaidTransaction {
        PlaidTransaction(id: id, accountID: account, date: plaidDate(offset), amount: amount, name: name)
    }

    @Test("El movimiento de Plaid se normaliza: día local, nombre de Plaid, comercio y la descripción del banco en la nota")
    func statementLine() throws {
        let t = PlaidTransaction(id: "t1", accountID: "a", date: "2026-12-03", amount: -1_250, name: "Uber 063015 SF**POOL**",
                                 originalDescription: "UBER *TRIP HELP.UBER.COM", merchant: "Uber")
        let line = try #require(t.statementLine(calendar: calendar))
        #expect(line.date == calendar.date(from: DateComponents(year: 2026, month: 12, day: 3)))
        #expect(line.amount == -1_250)
        #expect(line.details == "Uber 063015 SF**POOL**")
        #expect(line.payee == "Uber")
        #expect(line.memo == "UBER *TRIP HELP.UBER.COM")
        #expect(line.externalID == "t1")
        #expect(PlaidTransaction(id: "x", accountID: "a", date: "3-dic", amount: 0, name: "").statementLine(calendar: calendar) == nil)
    }

    @Test("Lo que manda el servidor se lee con sus nombres en español")
    func decodesServerPayload() throws {
        let json = """
        {"turno":"6f1c","altas":[{"id":"t1","cuenta":"a-che","fecha":"2026-12-01","monto":-525,"moneda":"USD",
        "nombre":"Starbucks","original":"","comercio":"Starbucks","cheque":""}],"cambios":[],"bajas":["t0"],
        "cuentas":[{"id":"a-che","nombre":"Plaid Checking","oficial":"","mascara":"0000","tipo":"depository",
        "subtipo":"checking","moneda":"USD","saldo":11000,"disponible":10000,"limite":null}],"historial":"inicial"}
        """
        let page = try JSONDecoder().decode(PlaidSyncPage.self, from: Data(json.utf8))
        #expect(page.turn == "6f1c")
        #expect(page.added.first?.amount == -525)
        #expect(page.added.first?.merchant == "Starbucks")
        #expect(page.removed == ["t0"])
        #expect(page.accounts.first?.current == 11_000)
        #expect(page.accounts.first?.limit == nil)
        #expect(BankHistoryStatus(server: page.history) == .initial)
        #expect(BankConnectionStatus(server: "pide_login") == .needsLogin)
    }

    @Test("El logo y la categoría del comercio llegan del servidor hasta el movimiento; del logo solo vale https")
    func merchantLogo() throws {
        let json = """
        {"id":"t1","cuenta":"a-che","fecha":"2026-12-01","monto":-1462,"moneda":"USD","nombre":"Wendy's","original":"",
        "comercio":"Wendy's","cheque":"","logo":"https://plaid-merchant-logos.plaid.com/wendys_1240.png",
        "categoria":"FOOD_AND_DRINK"}
        """
        let decoded = try JSONDecoder().decode(PlaidTransaction.self, from: Data(json.utf8))
        let line = try #require(decoded.statementLine(calendar: calendar))
        #expect(line.merchantLogoURL == "https://plaid-merchant-logos.plaid.com/wendys_1240.png")
        #expect(line.merchantCategory == "FOOD_AND_DRINK")
        for bad in ["http://plaid-merchant-logos.plaid.com/a.png", "file:///etc/hosts", "javascript:alert(1)", "logo.png", ""] {
            let t = PlaidTransaction(id: "t", accountID: "a", date: "2026-12-01", amount: -1, name: "X", logoURL: bad)
            #expect(t.statementLine(calendar: calendar)?.merchantLogoURL == "", "\(bad)")
        }

        let connection = try connect()
        let checking = try account("1010")
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-30))
        var wendys = transaction("p1", -2, -1_462, "Wendy's")
        wendys.logoURL = "https://plaid-merchant-logos.plaid.com/wendys_1240.png"
        wendys.category = "FOOD_AND_DRINK"
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [wendys, transaction("p2", -1, -30_000, "Zelle")]),
                                 to: connection, now: today)
        let inbox = try books.bankInbox(account: checking)
        let saved = try #require(inbox.first { $0.externalID == "p1" })
        #expect(saved.merchantLogoURL == "https://plaid-merchant-logos.plaid.com/wendys_1240.png")
        #expect(saved.merchantCategory == "FOOD_AND_DRINK")
        #expect(try #require(inbox.first { $0.externalID == "p2" }).merchantLogoURL.isEmpty)

        // El banco lo corrige después con el logo (aún por revisar): se pone al día.
        var zelle = transaction("p2", -1, -30_000, "Zelle")
        zelle.category = "TRANSFER_OUT"
        try books.applyPlaidSync(PlaidSyncPage(turn: "t2", modified: [zelle]), to: connection, now: today)
        #expect(try #require(try books.bankInbox(account: checking).first { $0.externalID == "p2" }).merchantCategory == "TRANSFER_OUT")
    }

    @Test("Lo traído antes del esquema 8 recibe el logo y la categoría al volver a traer el historial; nada más cambia")
    func fillsMerchantInfo() throws {
        let connection = try connect()
        let checking = try account("1010")
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-30))
        // Como llegaban con el servidor de antes: sin logo ni categoría.
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            transaction("p1", -3, -1_462, "Wendy's"), transaction("p2", -2, -30_000, "Zelle"), transaction("p3", -1, -2_000, "Shell"),
        ]), to: connection, now: today)
        #expect(try books.plaidTransactionsLackingMerchantInfo(of: connection) == 3)
        let before = try books.bankTransactions(account: checking)
        try books.categorize(try #require(before.first { $0.externalID == "p2" }), as: account("6100"))
        let shell = try #require(before.first { $0.externalID == "p3" })
        shell.payee = "Gasolina del camión"
        try books.context.save()

        // Volver a traer el historial: los mismos, ahora con logo y categoría, y uno nuevo.
        let logo = "https://plaid-merchant-logos.plaid.com/wendys_1240.png"
        var wendys = transaction("p1", -3, -1_462, "Wendy's")
        wendys.logoURL = logo
        wendys.category = "FOOD_AND_DRINK"
        var zelle = transaction("p2", -2, -30_000, "Zelle")
        zelle.category = "TRANSFER_OUT"
        var gas = transaction("p3", -1, -2_000, "Shell")
        gas.category = "TRANSPORTATION"
        gas.merchant = "Shell"
        var fresh = transaction("p4", 0, -500, "Nuevo")
        fresh.category = "GENERAL_MERCHANDISE"
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t2", added: [wendys, zelle, gas, fresh]), to: connection, now: today)
        #expect(summary.added == 1)
        #expect(summary.duplicates == 3)
        #expect(summary.merchantFilled == 3)
        #expect(try books.plaidTransactionsLackingMerchantInfo(of: connection) == 0)

        let after = try books.bankTransactions(account: checking)
        #expect(after.count == 4)
        let p1 = try #require(after.first { $0.externalID == "p1" })
        #expect(p1.merchantLogoURL == logo)
        #expect(p1.merchantCategory == "FOOD_AND_DRINK")
        #expect(p1.status == .toReview)
        // Ya revisado: solo gana la categoría del comercio; sigue registrado.
        let p2 = try #require(after.first { $0.externalID == "p2" })
        #expect(p2.merchantCategory == "TRANSFER_OUT")
        #expect(p2.status == .categorized)
        // Lo que cambió la persona se queda.
        #expect(try #require(after.first { $0.externalID == "p3" }).payee == "Gasolina del camión")

        // Con logo ya puesto, otra vuelta no lo cambia.
        wendys.logoURL = "https://plaid-merchant-logos.plaid.com/otro.png"
        let again = try books.applyPlaidSync(PlaidSyncPage(turn: "t3", added: [wendys]), to: connection, now: today)
        #expect(again.merchantFilled == 0)
        #expect(try #require(try books.bankTransactions(account: checking).first { $0.externalID == "p1" }).merchantLogoURL == logo)
    }

    @Test("Al conectar se guardan el banco y sus cuentas sin atar, desde el 1 de enero; volver a guardarlo no lo repite")
    func addConnection() throws {
        let connection = try connect()
        #expect(connection.institutionName == "First Platypus Bank")
        #expect(connection.status == .active)
        let feeds = try books.bankFeeds(of: connection)
        #expect(feeds.count == 2)
        #expect(feeds.allSatisfy { $0.accountID == nil })
        let startOfYear = try #require(calendar.dateInterval(of: .year, for: today)?.start)
        #expect(feeds.allSatisfy { $0.importFrom == startOfYear })
        #expect(try feed("a-tdc").isCreditCard)
        #expect(try feed("a-tdc").currentBalance == 41_000)

        _ = try connect()
        #expect(try books.bankConnections().count == 1)
        #expect(try books.bankFeeds().count == 2)
    }

    @Test("Sugiere la cuenta de los libros por los últimos dígitos y trae desde el día del último importado a mano")
    func suggestions() throws {
        _ = try connect()
        let checking = try account("1010")
        try books.updateAccount(checking, with: AccountInput(code: "1010", name: checking.name, subtype: .bank, last4: "0000"))
        #expect(try books.suggestedLedgerAccount(for: feed("a-che"))?.id == checking.id)
        #expect(try books.suggestedLedgerAccount(for: feed("a-tdc")) == nil || books.suggestedLedgerAccount(for: feed("a-tdc"))?.subtype == .creditCard)

        try books.importStatementLines([BankStatementLine(date: day(-10), amount: -100, details: "CSV", externalID: "csv1")],
                                       source: .csv, into: checking)
        // Revisión 3: ese mismo día (lo que ya estaba se empareja por día e importe), no el siguiente.
        #expect(try books.suggestedImportStart(for: checking, today: today) == day(-10))
        #expect(try books.suggestedImportStart(for: account("1020"), today: today) == calendar.dateInterval(of: .year, for: today)?.start)
    }

    @Test("Una cuenta de los libros recibe de una sola cuenta del banco")
    func oneFeedPerAccount() throws {
        _ = try connect()
        let checking = try account("1010")
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-30))
        #expect(throws: BookkeepingError.self) { try books.setBankFeed(feed("a-tdc"), account: checking, importFrom: day(-30)) }
        #expect(throws: BookkeepingError.self) { try books.setBankFeed(feed("a-tdc"), account: account("5000"), importFrom: day(-30)) }
    }

    @Test("Crear la cuenta de los libros para una del banco: tarjeta con sus últimos dígitos")
    func createLedgerAccount() throws {
        _ = try connect()
        let card = try books.createLedgerAccount(for: feed("a-tdc"))
        #expect(card.subtype == .creditCard)
        #expect(card.name == "Plaid Credit Card")
        #expect(card.last4 == "3333")
    }

    @Test("Sincronizar: entra lo de las cuentas atadas desde «Traer desde», sin repetir si llega otra vez")
    func applyAdded() throws {
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: account("1010"), importFrom: day(-5))
        let page = PlaidSyncPage(turn: "t", added: [
            transaction("p1", -5, -2_500, "Starbucks"),
            transaction("p2", -1, 150_000, "Depósito"),
            transaction("p0", -6, -999, "Antes de traer desde"),
            transaction("p3", account: "a-tdc", -1, -4_000, "Tarjeta sin atar"),
        ], accounts: [PlaidAccount(id: "a-che", name: "Plaid Checking", mask: "0000", type: "depository", subtype: "checking",
                                   current: 99_900)], history: "inicial")
        let summary = try books.applyPlaidSync(page, to: connection, now: today)
        #expect(summary.added == 2)
        #expect(summary.skipped == 2)
        let inbox = try books.bankInbox(account: account("1010"))
        #expect(Set(inbox.map(\.externalID)) == ["p1", "p2"])
        #expect(inbox.allSatisfy { $0.source == .plaid })
        #expect(try feed("a-che").currentBalance == 99_900)
        #expect(connection.history == .initial)
        #expect(connection.lastSyncAt == today)

        // La misma página otra vez (un aparato que no confirmó): no repite.
        let again = try books.applyPlaidSync(page, to: connection, now: today)
        #expect(again.added == 0)
        #expect(again.duplicates == 2)
        #expect(try books.bankInbox(account: account("1010")).count == 2)
    }

    @Test("Lo que el banco corrige o quita solo cambia si sigue por revisar")
    func applyModifiedAndRemoved() throws {
        let connection = try connect()
        let checking = try account("1010")
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-30))
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            transaction("p1", -3, -2_500, "Starbucks"), transaction("p2", -2, -7_000, "Home Depot"),
            transaction("p3", -1, -1_000, "Duplicado"),
        ]), to: connection, now: today)
        let homeDepot = try #require(try books.bankInbox(account: checking).first { $0.externalID == "p2" })
        try books.categorize(homeDepot, as: account("6100"))

        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t2",
            modified: [transaction("p1", -3, -2_650, "Starbucks #12"), transaction("p2", -2, -7_500, "Home Depot")],
            removed: ["p2", "p3"]), to: connection, now: today)
        #expect(summary.updated == 1)
        #expect(summary.removed == 1)
        let all = try books.bankTransactions(account: checking)
        #expect(Set(all.map(\.externalID)) == ["p1", "p2"])
        let starbucks = try #require(all.first { $0.externalID == "p1" })
        #expect(starbucks.amount == -2_650)
        #expect(starbucks.details == "Starbucks #12")
        // El registrado no cambia aunque el banco lo corrija o lo quite.
        let registered = try #require(all.first { $0.externalID == "p2" })
        #expect(registered.amount == -7_000)
        #expect(registered.status == .categorized)
    }

    @Test("Los repetidos de dos aparatos se quitan y se queda el revisado")
    func removeDuplicates() throws {
        let connection = try connect()
        let checking = try account("1010")
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-30))
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [transaction("p1", -3, -2_500, "Starbucks")]),
                                 to: connection, now: today)
        // Lo que dejaría iCloud al juntar lo de otro aparato: el mismo movimiento dos veces.
        let twin = BankTransaction(accountID: checking.id, date: day(-3), amount: -2_500, details: "Starbucks",
                                   externalID: "p1", source: .plaid)
        books.insert(twin)
        try books.context.save()
        try books.categorize(twin, as: account("6100"))
        #expect(try books.bankTransactions(account: checking).count == 2)
        #expect(try books.removeDuplicatePlaidTransactions() == 1)
        let left = try books.bankTransactions(account: checking)
        #expect(left.count == 1)
        #expect(left.first?.status == .categorized)
    }

    @Test("Desconectar deja lo traído y la conexión como desconectada")
    func disconnect() throws {
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: account("1010"), importFrom: day(-30))
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [transaction("p1", -3, -2_500)]), to: connection, now: today)
        try books.disconnectBankConnection(connection)
        #expect(try books.bankConnections().isEmpty)
        #expect(try books.bankConnections(includeDisconnected: true).count == 1)
        #expect(try books.bankTransactions(account: account("1010")).count == 1)
        #expect(try books.bankFeed(for: account("1010")) == nil)
    }

    @Test("Una sincronización que termina después de desconectar no vuelve a dejar el banco conectado")
    func syncAfterDisconnect() throws {
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: account("1010"), importFrom: day(-30))
        try books.disconnectBankConnection(connection)
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [transaction("p1", -3, -2_500)]), to: connection, now: today)
        #expect(connection.status == .disconnected)
        #expect(try books.bankConnections().isEmpty)
    }

    @Test("Alta con «Conectar mi banco al terminar»: el saldo inicial es el de hoy según el banco menos lo traído")
    func openingFromBank() throws {
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: account("1010"), importFrom: day(-10))
        try books.setBankFeed(feed("a-tdc"), account: account("2100"), importFrom: day(-10))
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            transaction("p1", -5, -2_500, "Starbucks"),
            transaction("p2", -1, 150_000, "Depósito"),
            transaction("c1", account: "a-tdc", -3, -4_000, "Compra"),
            transaction("c2", account: "a-tdc", -2, 1_000, "Pago"),
        ], accounts: [
            PlaidAccount(id: "a-che", name: "Plaid Checking", mask: "0000", type: "depository", subtype: "checking", current: 200_000),
            PlaidAccount(id: "a-tdc", name: "Plaid Credit Card", mask: "3333", type: "credit", subtype: "credit card", current: 41_000),
        ]), to: connection, now: today)

        let entries = try books.recordOpeningBalancesFromBank(connection)
        #expect(entries.count == 2)
        #expect(entries.allSatisfy { $0.source == .opening && $0.date == day(-10) })
        let lines = entries.flatMap { $0.lines ?? [] }
        func line(_ code: String) -> JournalLine? { lines.first { $0.account?.code == code } }
        // Banco: 2,000.00 hoy − (1,500.00 − 25.00) traído = 525.00 al empezar.
        #expect(line("1010")?.debit == 52_500)
        // Tarjeta: se deben 410.00 hoy; desde entonces 40.00 de compras y 10.00 de pago: se debían 380.00.
        #expect(line("2100")?.credit == 38_000)
        #expect(Set(entries.map(\.number)).count == 2)

        // Otra vez (otra sincronización): esas cuentas ya tienen saldo de apertura.
        #expect(try books.recordOpeningBalancesFromBank(connection).isEmpty)
    }

    // MARK: Revisión del 9-dic

    @Test("Reconectar el mismo banco: va a la cuenta de antes y trae desde el día de lo último que llegó")
    func reconnectSameBank() throws {
        let checking = try account("1010")
        try books.updateAccount(checking, with: AccountInput(code: "1010", name: checking.name, subtype: .bank, last4: "0000"))
        let old = try connect()
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-60))
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [transaction("p-old", -20, -2_500)]), to: old, now: today)
        try books.disconnectBankConnection(old)

        // Plaid da otro Item y otros ids al volver a conectar.
        let new = try books.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-2", institution: "First Platypus Bank"),
            accounts: [PlaidAccount(id: "b-che", name: "Plaid Checking", mask: "0000", type: "depository", subtype: "checking", current: 11_000)]),
            now: today)
        let newFeed = try #require(try books.bankFeeds(of: new).first)
        #expect(try books.suggestedLedgerAccount(for: newFeed)?.id == checking.id)
        #expect(try books.suggestedImportStart(for: checking, today: today) == day(-20))
        try books.setBankFeed(newFeed, account: checking, importFrom: day(-20))
        #expect(try books.bankFeed(for: checking)?.id == newFeed.id)

        // Lo de antes no se repite: solo entra lo posterior.
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            PlaidTransaction(id: "q-old", accountID: "b-che", date: plaidDate(-20), amount: -2_500, name: "Pago"),
            PlaidTransaction(id: "q-new", accountID: "b-che", date: plaidDate(-2), amount: -900, name: "Pago"),
        ]), to: new, now: today)
        #expect(summary.added == 1)
        #expect(try books.bankTransactions(account: checking).count == 2)
    }

    @Test("Mientras un banco sigue conectado, su cuenta no se sugiere ni se acepta para otro")
    func liveFeedStillTakesAccount() throws {
        let checking = try account("1010")
        try books.updateAccount(checking, with: AccountInput(code: "1010", name: checking.name, subtype: .bank, last4: "0000"))
        _ = try connect()
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-60))
        let other = try books.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-2", institution: "Otro banco"),
            accounts: [PlaidAccount(id: "b-che", name: "Checking", mask: "0000", type: "depository", subtype: "checking", current: 0)]),
            now: today)
        let otherFeed = try #require(try books.bankFeeds(of: other).first)
        #expect(try books.suggestedLedgerAccount(for: otherFeed)?.id != checking.id)
        #expect(throws: BookkeepingError.self) { try books.setBankFeed(otherFeed, account: checking, importFrom: day(-30)) }
    }

    @Test("Con otra empresa abierta, lo de un banco entra en la suya y no se pierde")
    func syncWithOtherActiveCompany() throws {
        let savedDefaults = ActiveCompany.defaults
        ActiveCompany.defaults = UserDefaults(suiteName: "plaid-otra-empresa-\(UUID())")!
        let savedLimit = Bookkeeper.companyLimit
        Bookkeeper.companyLimit = CompanyLimits.accountant
        defer { ActiveCompany.defaults = savedDefaults; Bookkeeper.companyLimit = savedLimit }

        let container = try ChirograStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let base = Bookkeeper(context: context, actor: "A")
        let aID = try base.setUpCompany(legalName: "Empresa A", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US")).id
        let booksA = base.forCompany(aID)
        let connection = try booksA.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-a", institution: "Banco"),
            accounts: [PlaidAccount(id: "a-che", name: "Checking", mask: "0000", type: "depository", subtype: "checking", current: 1_000)]),
            now: today)
        let checkingA = try #require(try booksA.accounts().first { $0.code == "1010" })
        try booksA.setBankFeed(try #require(try booksA.bankFeeds().first), account: checkingA, importFrom: day(-30))

        // Se abre otra empresa (como en el selector) y llega la sincronización con los libros «de la abierta».
        let b = try booksA.forNewCompany()
        try b.setUpCompany(legalName: "Empresa B", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        #expect(ActiveCompany.id != aID)
        let summary = try Bookkeeper(context: context).applyPlaidSync(
            PlaidSyncPage(turn: "t", added: [PlaidTransaction(id: "p1", accountID: "a-che", date: plaidDate(-1), amount: -5_000, name: "Starbucks")]),
            to: connection, now: today)
        #expect(summary.added == 1)
        #expect(try booksA.bankTransactions(account: checkingA).count == 1)
        #expect(try context.fetch(FetchDescriptor<BankFeed>()).count == 1)
    }

    @Test("Un movimiento de Plaid con un importe imposible se salta")
    func hugePlaidAmountSkipped() throws {
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: account("1010"), importFrom: day(-30))
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [transaction("p1", -3, 5_000_000_000_000_000)]),
                                               to: connection, now: today)
        #expect(summary.added == 0)
        #expect(summary.skipped == 1)
    }
}
