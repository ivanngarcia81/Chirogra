import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// Revisión 3 (9-dic): los hallazgos de la revisión 2 sobre Plaid (`Rev2PlaidTests`, en la copia de la revisión),
/// ahora como pruebas de que ya está bien.
@MainActor
extension PlaidSyncTests {

    /// Reconecta el mismo banco: el viejo trae `lastOld` a la 1010, se desconecta y el nuevo va a la misma cuenta con la
    /// fecha sugerida. Devuelve (vieja, nueva, cuenta de los libros, feed nuevo).
    func reconnectToSameAccount(lastOld offset: Int = -20, oldAmounts: [Int64] = [-2_500]) throws
        -> (BankConnection, BankConnection, Account, BankFeed) {
        let checking = try account("1010")
        try books.updateAccount(checking, with: AccountInput(code: "1010", name: checking.name, subtype: .bank, last4: "0000"))
        let old = try connect()
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-60))
        let added = oldAmounts.enumerated().map { transaction("p-old-\($0.offset)", offset, $0.element) }
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: added), to: old, now: today)
        try books.disconnectBankConnection(old)
        let new = try books.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-2", institution: "First Platypus Bank"),
            accounts: [PlaidAccount(id: "b-che", name: "Plaid Checking", mask: "0000", type: "depository", subtype: "checking", current: 11_000)]),
            now: today)
        let newFeed = try #require(try books.bankFeeds(of: new).first)
        try books.setBankFeed(newFeed, account: checking, importFrom: books.suggestedImportStart(for: checking, today: today))
        return (old, new, checking, newFeed)
    }

    func newLine(_ id: String, _ offset: Int, _ amount: Int64, _ name: String = "Pago") -> PlaidTransaction {
        PlaidTransaction(id: id, accountID: "b-che", date: plaidDate(offset), amount: amount, name: name)
    }

    func count(_ account: Account, day offset: Int, amount: Int64) throws -> Int {
        try books.bankTransactions(account: account).count { $0.date == day(offset) && $0.amount == amount }
    }

    // MARK: 1 · Una cuenta reconectada se ve desconectada

    @Test("Revisión 3 (B1): tras reconectar, las pantallas eligen la cuenta del banco nuevo, la de la conexión viva")
    func reconnectedAccountPicksLiveFeed() throws {
        let (old, _, checking, newFeed) = try reconnectToSameAccount()
        // Como las pantallas: `@CompanyQuery(sort: \BankFeed.createdAt)` (la vieja va primero) y todas las conexiones.
        let feeds = try container.mainContext.fetch(FetchDescriptor<BankFeed>(sortBy: [SortDescriptor(\.createdAt)]))
        let all = try books.bankConnections(includeDisconnected: true)
        #expect(feeds.first { $0.accountID == checking.id }?.connectionID == old.id)     // lo que hacían
        #expect(BankFeedRules.feed(for: checking.id, feeds: feeds, connections: all)?.id == newFeed.id)
        // Con solo las vivas (Banca del iPad, la tabla del Mac) también.
        #expect(BankFeedRules.feed(for: checking.id, feeds: feeds, connections: try books.bankConnections())?.id == newFeed.id)
        #expect(try books.bankFeed(for: checking)?.id == newFeed.id)
    }

    @Test("Revisión 3 (B1): con todos los bancos desconectados, la cuenta del más reciente (para «Desconectada» por falta de plan)")
    func allDisconnectedPicksMostRecent() throws {
        let (_, new, checking, newFeed) = try reconnectToSameAccount()
        try books.disconnectBankConnection(new)
        let feeds = try books.bankFeeds()
        #expect(BankFeedRules.feed(for: checking.id, feeds: feeds, connections: try books.bankConnections(includeDisconnected: true))?.id == newFeed.id)
        #expect(BankFeedRules.feed(for: nil, feeds: feeds, connections: []) == nil)
    }

    @Test("Revisión 3 (B1): «Va a» del Mac no ofrece las cuentas de un banco vivo, sí las de uno desconectado")
    func macCandidatesUseLiveRule() throws {
        let (old, new, checking, newFeed) = try reconnectToSameAccount()
        let feeds = try books.bankFeeds()
        let all = try books.bankConnections(includeDisconnected: true)
        let oldFeed = try #require(try books.bankFeeds(of: old).first { $0.plaidAccountID == "a-che" })
        // Para la cuenta del banco nuevo: la del viejo (desconectado) no la ocupa.
        #expect(!BankFeedRules.takenAccounts(feeds: feeds, connections: all, except: newFeed).contains(checking.id))
        // Para la vieja, la ocupa la nueva (viva).
        #expect(BankFeedRules.takenAccounts(feeds: feeds, connections: all, except: oldFeed).contains(checking.id))
        #expect(new.status == .active)
    }

    @Test("Revisión 3 (B1): los recuentos de un banco no suman lo del banco de antes en la misma cuenta")
    func broughtCountSplitsOldAndNew() throws {
        let (old, new, checking, _) = try reconnectToSameAccount(lastOld: -20, oldAmounts: [-2_500, -1_000])
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [newLine("q-1", -2, -900)]), to: new, now: today)
        let plaid = try books.bankTransactions(account: checking).filter { $0.source == .plaid }
        let feeds = try books.bankFeeds()
        let all = try books.bankConnections(includeDisconnected: true)
        // `connect()` y el nuevo se crean con `now: today` (medianoche): se pone la hora real a cada uno.
        old.connectedAt = plaid.map(\.importedAt).min()!.addingTimeInterval(-1)
        new.connectedAt = try #require(feeds.first { $0.connectionID == new.id }).createdAt
        #expect(BankFeedRules.broughtCount(of: new, feeds: feeds, connections: all, transactions: plaid) == 1)
        #expect(BankFeedRules.broughtCount(of: old, feeds: feeds, connections: all, transactions: plaid) == 2)
    }

    // MARK: 4 · Reconectar: el último día

    @Test("Revisión 3 (B2): al reconectar se trae desde el último día y entra lo que el banco asentó ese día después")
    func reconnectKeepsRestOfLastDay() throws {
        let (_, new, checking, newFeed) = try reconnectToSameAccount(lastOld: -3)
        #expect(newFeed.importFrom == day(-3))
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            newLine("q-old", -3, -2_500),
            newLine("q-tarde", -3, -7_700, "Cheque 1043"),
            newLine("q-hoy", 0, -300),
        ]), to: new, now: today)
        #expect(summary.added == 2)
        #expect(summary.duplicates == 1)
        #expect(summary.skipped == 0)
        #expect(try books.bankTransactions(account: checking).count == 3)
        #expect(try count(checking, day: -3, amount: -2_500) == 1)
        #expect(try count(checking, day: -3, amount: -7_700) == 1)
    }

    @Test("Revisión 3 (B3): con una fecha anterior a la sugerida no se repite lo que ya estaba")
    func reconnectEarlierDateDoesNotDuplicate() throws {
        let (_, new, checking, newFeed) = try reconnectToSameAccount()
        try books.setBankFeed(newFeed, account: checking, importFrom: day(-60))
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            newLine("q-antes", -30, -4_000),       // no estaba: entra
            newLine("q-old", -20, -2_500),         // ya estaba del banco viejo
            newLine("q-despues", -10, -100),
        ]), to: new, now: today)
        #expect(summary.added == 2)
        #expect(try count(checking, day: -20, amount: -2_500) == 1)
        #expect(try books.bankTransactions(account: checking).count == 3)
        #expect(try books.removeDuplicatePlaidTransactions() == 0)
    }

    @Test("Revisión 3: dos cafés iguales el mismo día y uno ya estaba: entra el otro, aunque lleguen en vueltas distintas")
    func overlapAcrossPages() throws {
        let (_, new, checking, _) = try reconnectToSameAccount(lastOld: -3, oldAmounts: [-450])
        let first = try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [newLine("cafe-a", -3, -450, "Café")]), to: new, now: today)
        #expect(first.added == 0)
        let second = try books.applyPlaidSync(PlaidSyncPage(turn: "2", added: [newLine("cafe-b", -3, -450, "Café")]), to: new, now: today)
        #expect(second.added == 1)
        // La primera vuelta otra vez (no se confirmó el turno): no entra nada.
        let again = try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [newLine("cafe-a", -3, -450, "Café"),
                                                                                 newLine("cafe-b", -3, -450, "Café")]),
                                             to: new, now: today)
        #expect(again.added == 0)
        #expect(again.duplicates == 2)
        #expect(try count(checking, day: -3, amount: -450) == 2)
    }

    @Test("Revisión 3: dos cafés ya estaban y el banco nuevo trae tres: entra uno")
    func overlapMultiset() throws {
        let (_, new, checking, _) = try reconnectToSameAccount(lastOld: -3, oldAmounts: [-450, -450])
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            newLine("c1", -3, -450, "Café"), newLine("c2", -3, -450, "Café"), newLine("c3", -3, -450, "Café"),
        ]), to: new, now: today)
        #expect(summary.added == 1)
        #expect(summary.duplicates == 2)
        #expect(try count(checking, day: -3, amount: -450) == 3)
    }

    @Test("Revisión 3: lo de antes de «Traer desde» se sigue saltando y lo saltado por traslape no se ve en ninguna lista")
    func overlapLeavesEarlierDaysAndIsInvisible() throws {
        let (_, new, checking, _) = try reconnectToSameAccount(lastOld: -3)
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            newLine("q-antes", -5, -1_000),        // antes de «Traer desde» (día -3): se salta como siempre
            newLine("q-old", -3, -2_500),
        ]), to: new, now: today)
        #expect(summary.skipped == 1)
        #expect(summary.duplicates == 1)
        #expect(summary.added == 0)
        #expect(try books.bankTransactions(account: checking).count == 1)
        #expect(try books.bankInbox().count == 1)
        #expect(try books.bankTransactions(status: .toReview).count == 1)
        #expect(try books.plaidTransactionsLackingMerchantInfo(of: new) == 1)    // solo el del banco viejo
        #expect(try books.suggestedImportStart(for: checking, today: today) == day(-3))
    }

    @Test("Revisión 3: si el banco quita un movimiento saltado por traslape, su sitio queda libre")
    func removedOverlapFreesSlot() throws {
        let (_, new, checking, _) = try reconnectToSameAccount(lastOld: -3)
        try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [newLine("q-old", -3, -2_500)]), to: new, now: today)
        try books.applyPlaidSync(PlaidSyncPage(turn: "2", removed: ["q-old"]), to: new, now: today)
        // El banco lo vuelve a dar con otro id: sigue emparejado con el del banco viejo.
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "3", added: [newLine("q-old-2", -3, -2_500)]), to: new, now: today)
        #expect(summary.added == 0)
        #expect(try count(checking, day: -3, amount: -2_500) == 1)
    }

    @Test("Revisión 3: un archivo importado hasta un día también se empareja con lo que trae el banco ese día")
    func overlapWithFile() throws {
        let checking = try account("1010")
        try books.importStatementLines([
            BankStatementLine(date: day(-4), amount: -100, details: "CSV a", externalID: "csv1"),
            BankStatementLine(date: day(-4), amount: -200, details: "CSV b", externalID: "csv2"),
        ], source: .csv, into: checking)
        #expect(try books.suggestedImportStart(for: checking, today: today) == day(-4))
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-4))
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            transaction("p1", -4, -100), transaction("p2", -4, -900), transaction("p3", -2, -200),
        ]), to: connection, now: today)
        #expect(summary.added == 2)
        #expect(try books.bankTransactions(account: checking).count == 4)
    }

    // MARK: 6 · Volver a elegir la misma cuenta

    @Test("Revisión 3 (B5): «Traer desde» sugerido no cuenta lo que trajo la propia cuenta del banco")
    func suggestionExcludesOwnFeed() throws {
        let checking = try account("1010")
        try books.importStatementLines([BankStatementLine(date: day(-40), amount: -100, details: "CSV", externalID: "csv1")],
                                       source: .csv, into: checking)
        let connection = try connect()
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-40))
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [transaction("p1", -1, -900)]), to: connection, now: today)
        #expect(try books.suggestedImportStart(for: checking, excluding: feed("a-che"), today: today) == day(-40))
        // Sin decir cuál, cuenta todo (la cuenta de un banco nuevo que aún no trajo nada).
        #expect(try books.suggestedImportStart(for: checking, today: today) == day(-1))
    }

    // MARK: 7 · Un banco que pide volver a entrar

    @Test("Revisión 3 (B4): el mismo banco conectado otra vez mientras el de antes pide volver a entrar va a la cuenta de antes y la suelta el viejo")
    func needsLoginSameBankReleasesAccount() throws {
        let checking = try account("1010")
        try books.updateAccount(checking, with: AccountInput(code: "1010", name: checking.name, subtype: .bank, last4: "0000"))
        let old = try connect()
        let oldFeed = try feed("a-che")
        try books.setBankFeed(oldFeed, account: checking, importFrom: day(-60))
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [transaction("p-old", -20, -2_500)]), to: old, now: today)
        try books.markBankConnection(old, status: .needsLogin, errorCode: "ITEM_LOGIN_REQUIRED")
        let new = try books.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-2", institution: "First Platypus Bank"),
            accounts: [PlaidAccount(id: "b-che", name: "Plaid Checking", mask: "0000", type: "depository", subtype: "checking", current: 0)]),
            now: today)
        let newFeed = try #require(try books.bankFeeds(of: new).first)
        #expect(try books.suggestedLedgerAccount(for: newFeed)?.id == checking.id)
        #expect(try books.suggestedImportStart(for: checking, today: today) == day(-20))
        try books.setBankFeed(newFeed, account: checking, importFrom: day(-20))
        #expect(oldFeed.accountID == nil)                 // al volver a entrar en el viejo, no traería lo mismo otra vez
        #expect(try books.bankFeed(for: checking)?.id == newFeed.id)
        // Lo del viejo no se repite.
        try books.applyPlaidSync(PlaidSyncPage(turn: "t", added: [newLine("q-old", -20, -2_500)]), to: new, now: today)
        #expect(try books.bankTransactions(account: checking).count == 1)
    }

    @Test("Revisión 3: un banco que pide volver a entrar sigue ocupando la cuenta para un banco de otra institución")
    func needsLoginOtherBankStillTakes() throws {
        let checking = try account("1010")
        try books.updateAccount(checking, with: AccountInput(code: "1010", name: checking.name, subtype: .bank, last4: "0000"))
        let old = try connect()
        try books.setBankFeed(feed("a-che"), account: checking, importFrom: day(-60))
        try books.markBankConnection(old, status: .needsLogin, errorCode: "ITEM_LOGIN_REQUIRED")
        let other = try books.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-2", institution: "Otro banco"),
            accounts: [PlaidAccount(id: "b-che", name: "Checking", mask: "0000", type: "depository", subtype: "checking", current: 0)]),
            now: today)
        let otherFeed = try #require(try books.bankFeeds(of: other).first)
        #expect(try books.suggestedLedgerAccount(for: otherFeed)?.id != checking.id)
        #expect(throws: BookkeepingError.self) { try books.setBankFeed(otherFeed, account: checking, importFrom: day(-30)) }
    }

    @Test("Revisión 3: al terminar Plaid se reconoce un banco que ya está conectado (misma institución y últimos dígitos)")
    func recognizesExistingConnection() throws {
        let old = try connect()
        let connections = try books.bankConnections()
        let feeds = try books.bankFeeds()
        #expect(BankFeedRules.existingConnection(institution: "first platypus bank", masks: ["0000"], connections: connections, feeds: feeds) == old)
        #expect(BankFeedRules.existingConnection(institution: "First Platypus Bank", masks: [], connections: connections, feeds: feeds) == old)
        // Otro inicio de sesión en el mismo banco, con otras cuentas: se deja conectar.
        #expect(BankFeedRules.existingConnection(institution: "First Platypus Bank", masks: ["9999"], connections: connections, feeds: feeds) == nil)
        #expect(BankFeedRules.existingConnection(institution: "Otro banco", masks: ["0000"], connections: connections, feeds: feeds) == nil)
        try books.disconnectBankConnection(old)
        #expect(BankFeedRules.existingConnection(institution: "First Platypus Bank", masks: ["0000"],
                                                 connections: try books.bankConnections(includeDisconnected: true), feeds: feeds) == nil)
    }

    // MARK: 8 · Empresa abierta

    @Test("Revisión 3 (A1): borrar la cuenta desconecta en los libros los bancos de todas las empresas")
    func deleteAccountAllCompanies() throws {
        let savedDefaults = ActiveCompany.defaults
        ActiveCompany.defaults = UserDefaults(suiteName: "rev3-borrar-\(UUID())")!
        let savedLimit = Bookkeeper.companyLimit
        Bookkeeper.companyLimit = CompanyLimits.accountant
        defer { ActiveCompany.defaults = savedDefaults; Bookkeeper.companyLimit = savedLimit }

        let store = try ChirograStore.makeContainer(inMemory: true)
        let context = store.mainContext
        let base = Bookkeeper(context: context, actor: "A")
        let aID = try base.setUpCompany(legalName: "Empresa A", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US")).id
        let booksA = base.forCompany(aID)
        let connA = try booksA.addBankConnection(PlaidConnectResult(connection: PlaidConnectionInfo(id: "c-a", institution: "Banco A"),
            accounts: [PlaidAccount(id: "a1", name: "Checking", mask: "1111", type: "depository", subtype: "checking", current: 0)]), now: today)
        let b = try booksA.forNewCompany().setUpCompany(legalName: "Empresa B", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        let booksB = base.forCompany(b.id)
        let connB = try booksB.addBankConnection(PlaidConnectResult(connection: PlaidConnectionInfo(id: "c-b", institution: "Banco B"),
            accounts: [PlaidAccount(id: "b1", name: "Checking", mask: "2222", type: "depository", subtype: "checking", current: 0)]), now: today)
        let checkingB = try #require(try booksB.accounts().first { $0.code == "1010" })
        try booksB.setBankFeed(try #require(try booksB.bankFeeds(of: connB).first), account: checkingB, importFrom: day(-30))

        // Lo que hace ahora `ChirograAccountView.deleteAccount` con A abierta: todas, cada una en los libros de su empresa.
        ActiveCompany.id = aID
        for connection in try context.fetch(FetchDescriptor<BankConnection>()) where connection.status != .disconnected {
            try base.forCompany(try #require(connection.companyID)).disconnectBankConnection(connection)
        }
        #expect(connA.status == .disconnected)
        #expect(connB.status == .disconnected)
        #expect(!(try booksB.ledgerAccountsTakenByBankFeeds().contains(checkingB.id)))
        #expect(try booksB.auditLog().contains { $0.action == "disconnect" })
    }

    @Test("Revisión 3 (A2): un extracto se guarda en la empresa de su cuenta aunque entretanto se abra otra")
    func statementSavedInAccountCompany() throws {
        let savedDefaults = ActiveCompany.defaults
        ActiveCompany.defaults = UserDefaults(suiteName: "rev3-extracto-\(UUID())")!
        let savedLimit = Bookkeeper.companyLimit
        Bookkeeper.companyLimit = CompanyLimits.accountant
        defer { ActiveCompany.defaults = savedDefaults; Bookkeeper.companyLimit = savedLimit }

        let store = try ChirograStore.makeContainer(inMemory: true)
        let context = store.mainContext
        let base = Bookkeeper(context: context, actor: "A")
        let aID = try base.setUpCompany(legalName: "Empresa A", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US")).id
        let checkingA = try #require(try base.forCompany(aID).accounts().first { $0.code == "1010" })
        // `ReconciliationStatementSection.download` fija al empezar los libros de la empresa de la cuenta.
        let pinned = Bookkeeper(context: context).forCompany(try #require(checkingA.companyID))
        let bID = try base.forCompany(aID).forNewCompany()
            .setUpCompany(legalName: "Empresa B", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US")).id
        #expect(ActiveCompany.id == bID)
        let doc = try pinned.saveBankStatement(accountID: checkingA.id, plaidStatementID: "s1", periodEnd: day(-9),
                                               filename: "x.pdf", data: Data([1]))
        #expect(doc.companyID == aID)
        #expect(try base.forCompany(aID).bankStatements(accountID: checkingA.id).count == 1)
    }
}
