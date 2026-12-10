import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// Revisión 5 (9-dic): los apuntes de lo saltado al volver a conectar un banco no se ven ni se tocan, y una importación
/// grande (de un archivo o de Plaid) tarda lo que sus filas, no su cuadrado.
@MainActor
@Suite("Banco: revisión 5")
struct Rev5PlaidTests {
    /// Las piezas de las pruebas de Plaid (`PlaidSyncTests`, `Rev3PlaidTests`): reconectar el mismo banco, sus líneas…
    let plaid: PlaidSyncTests

    init() throws {
        plaid = try PlaidSyncTests()
    }

    var books: Bookkeeper { plaid.books }
    var context: ModelContext { plaid.container.mainContext }

    /// Todos los movimientos sin cuenta (los apuntes del traslape), leídos sin pasar por los filtros de las pantallas.
    func marks() throws -> [BankTransaction] {
        try context.fetch(FetchDescriptor<BankTransaction>(predicate: #Predicate { $0.accountID == nil }))
    }

    /// Reconecta el mismo banco con un café ya traído por el banco de antes el día -3, y el nuevo lo vuelve a traer: queda
    /// un apunte del traslape.
    func reconnectWithMark() throws -> (connection: BankConnection, account: Account, mark: BankTransaction) {
        let (_, new, checking, _) = try plaid.reconnectToSameAccount(lastOld: -3, oldAmounts: [-450])
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [plaid.newLine("cafe-a", -3, -450, "Café")]),
                                               to: new, now: plaid.today)
        #expect(summary.added == 0)
        #expect(summary.duplicates == 1)
        let mark = try #require(try marks().first)
        return (new, checking, mark)
    }

    // MARK: 1 · Apuntes del traslape

    @Test("Rev5: no hay movimientos legítimos sin cuenta: un archivo y Plaid siempre los ponen en una cuenta")
    func rev5OnlyMarksLackAccount() throws {
        let (connection, checking, mark) = try reconnectWithMark()
        try books.importStatementLines([BankStatementLine(date: plaid.day(-1), amount: -100, details: "CSV")], source: .csv,
                                       into: checking)
        try books.applyPlaidSync(PlaidSyncPage(turn: "2", added: [plaid.newLine("nuevo", -1, -700)]), to: connection,
                                 now: plaid.today)
        #expect(try marks().count == 1)
        #expect(mark.isOverlapMark)
        #expect(mark.ignoreReason == Bookkeeper.overlapReason)
        #expect(mark.companyID == checking.companyID)
        #expect(try books.bankTransactions().allSatisfy { !$0.isOverlapMark && $0.accountID != nil })
    }

    @Test("Rev5: el apunte del traslape no sale en Excluidos, en «Todas las cuentas» ni en ningún recuento")
    func rev5MarkHiddenEverywhere() throws {
        let (_, checking, _) = try reconnectWithMark()
        let ignored = BankTransactionStatus.ignored.rawValue
        let plaidSource = BankSourceKind.plaid.rawValue
        // Lo que piden las pantallas: Excluidos, todas las cuentas, lo de Plaid.
        #expect(try books.fetch(BankTransaction.self, BankTransaction.visible(#Predicate { $0.statusRaw == ignored })).isEmpty)
        #expect(try books.fetch(BankTransaction.self, BankTransaction.visible()).count == 1)
        #expect(try books.fetch(BankTransaction.self, BankTransaction.visible(#Predicate { $0.sourceRaw == plaidSource })).count == 1)
        #expect(try books.count(BankTransaction.self, BankTransaction.visible()) == 1)
        #expect(try books.bankTransactions(status: .ignored).isEmpty)
        #expect(try books.bankTransactions().count == 1)
        #expect(try books.bankTransactions(account: checking).count == 1)
        // Sin el filtro sí estaría: es lo que veían Excluidos del iPhone y las listas del iPad y el Mac.
        #expect(try books.fetch(BankTransaction.self, #Predicate { $0.statusRaw == ignored }).count == 1)
    }

    @Test("Rev5: «Devolver a la bandeja» y «Excluir» no hacen nada con un apunte del traslape")
    func rev5MarkActionsDoNothing() throws {
        let (_, _, mark) = try reconnectWithMark()
        let events = try books.auditLog().count
        try books.returnToInbox(mark)
        #expect(mark.status == .ignored)
        #expect(mark.ignoreReason == Bookkeeper.overlapReason)
        #expect(mark.accountID == nil)
        #expect(throws: BookkeepingError.self) { try books.ignore(mark, reason: "Personal") }
        #expect(mark.ignoreReason == Bookkeeper.overlapReason)
        #expect(try books.auditLog().count == events)
        // En la bandeja sigue solo el café que trajo el banco de antes.
        let inbox = try books.bankInbox()
        #expect(inbox.count == 1)
        #expect(inbox.allSatisfy { $0.id != mark.id })
    }

    /// Lo que dejaba la build 82 al tocar «Devolver a la bandeja» en uno: por revisar, sin cuenta y sin el motivo.
    func damage(_ mark: BankTransaction) throws {
        mark.status = .toReview
        mark.ignoreReason = ""
        mark.reviewedAt = nil
        try context.save()
    }

    @Test("Rev5: uno que la build 82 devolvió a la bandeja tampoco se ve, ni cuenta, ni se puede registrar")
    func rev5DamagedMarkStaysHidden() throws {
        let (_, checking, mark) = try reconnectWithMark()
        let toReview = BankTransactionStatus.toReview.rawValue
        let pendingNow = #Predicate<BankTransaction> { $0.statusRaw == toReview }
        // Por revisar antes: el café que trajo el banco de antes.
        let before = try context.fetchCount(FetchDescriptor(predicate: pendingNow))
        #expect(before == 1)
        try damage(mark)
        #expect(try context.fetchCount(FetchDescriptor(predicate: pendingNow)) == before + 1)
        #expect(try books.bankInbox().count == before)
        #expect(try books.bankInbox().allSatisfy { $0.id != mark.id })
        #expect(try books.count(BankTransaction.self, BankTransaction.visible(pendingNow)) == before)
        let overview = try #require(try books.companyOverviews().first)
        #expect(overview.bankTransactionsToReview == before)
        #expect(try books.clientSummaries().first?.bankToReview == before)
        // Una regla que encajaría no lo toca, aunque se lo pasen.
        let expense = try #require(try books.accounts().first { $0.subtype == .operatingExpense })
        try books.saveBankRule(BankRuleInput(name: "Café", matchText: "Café", amountSign: .outflow, targetAccountID: expense.id))
        #expect(try books.applyBankRules().categorized.isEmpty)
        #expect(try books.applyBankRules(to: [mark]).categorized.isEmpty)
        #expect(mark.categoryAccountID == checking.id)
        #expect(throws: BookkeepingError.self) { try books.categorize(mark, as: expense) }
        #expect(throws: BookkeepingError.self) { try books.ignore(mark) }
        try books.returnToInbox(mark)
        #expect(mark.accountID == nil)
        #expect(mark.status == .toReview)
    }

    @Test("Rev5: uno que la build 82 devolvió a la bandeja sigue contando como saltado en las vueltas siguientes")
    func rev5DamagedMarkStillCounts() throws {
        let (connection, checking, mark) = try reconnectWithMark()
        try damage(mark)
        // El otro café del mismo día es otro movimiento de verdad: entra (antes se saltaba también).
        let second = try books.applyPlaidSync(PlaidSyncPage(turn: "2", added: [plaid.newLine("cafe-b", -3, -450, "Café")]),
                                              to: connection, now: plaid.today)
        #expect(second.added == 1)
        #expect(try plaid.count(checking, day: -3, amount: -450) == 2)
        #expect(try marks().count == 1)
        // Si el banco quita el primero, el apunte se va (sin contarlo como un movimiento quitado por el banco).
        let third = try books.applyPlaidSync(PlaidSyncPage(turn: "3", removed: ["cafe-a"]), to: connection, now: plaid.today)
        #expect(third.removed == 0)
        #expect(try marks().isEmpty)
    }

    /// Desconecta `connection` y conecta otra vez el mismo banco (otra conexión, ids nuevos) a la misma cuenta, con
    /// «Traer desde» en `start` (sin él, el sugerido).
    func reconnectAgain(_ connection: BankConnection, to checking: Account, id: String, start: Date? = nil) throws -> BankConnection {
        try books.disconnectBankConnection(connection)
        let again = try books.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: id, institution: "First Platypus Bank"),
            accounts: [PlaidAccount(id: "x-che", name: "Plaid Checking", mask: "0000", type: "depository", subtype: "checking", current: 11_000)]),
            now: plaid.today)
        let feed = try #require(try books.bankFeeds(of: again).first)
        try books.setBankFeed(feed, account: checking,
                              importFrom: try start ?? books.suggestedImportStart(for: checking, today: plaid.today))
        return again
    }

    func line(_ id: String, _ offset: Int, _ amount: Int64, _ name: String) -> PlaidTransaction {
        PlaidTransaction(id: id, accountID: "x-che", date: plaid.plaidDate(offset), amount: amount, name: name)
    }

    @Test("Rev5: reconectar el mismo banco una segunda vez no repite lo que ya saltó la reconexión anterior")
    func rev5SecondReconnectSkipsAgain() throws {
        // El banco 1 trajo el café; el 2 lo saltó (apunte).
        let (connection, checking, _) = try reconnectWithMark()
        // El banco 3, con «Traer desde» sugerido (el día del café), lo vuelve a traer con otro id.
        let third = try reconnectAgain(connection, to: checking, id: "c-3")
        let summary = try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [line("cafe-3", -3, -450, "Café")]),
                                               to: third, now: plaid.today)
        #expect(summary.added == 0)
        #expect(summary.duplicates == 1)
        #expect(try plaid.count(checking, day: -3, amount: -450) == 1)
        #expect(try books.bankInbox().count == 1)
    }

    @Test("Rev5: con «Traer desde» anterior, la segunda reconexión salta lo del primer banco y lo del segundo")
    func rev5SecondReconnectEarlierStart() throws {
        let (_, second, checking, _) = try plaid.reconnectToSameAccount(lastOld: -3, oldAmounts: [-450])
        // El banco 2 salta el café del 1 y trae algo nuevo, la luz.
        let two = try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [plaid.newLine("cafe-2", -3, -450, "Café"),
                                                                             plaid.newLine("luz-2", -1, -9_000, "Luz")]),
                                           to: second, now: plaid.today)
        #expect(two.added == 1)
        // El banco 3 desde el día -5: los dos están ya, cada uno una vez.
        let third = try reconnectAgain(second, to: checking, id: "c-3", start: plaid.day(-5))
        let three = try books.applyPlaidSync(PlaidSyncPage(turn: "1", added: [line("cafe-3", -3, -450, "Café"),
                                                                               line("luz-3", -1, -9_000, "Luz")]),
                                             to: third, now: plaid.today)
        #expect(three.added == 0)
        #expect(three.duplicates == 2)
        #expect(try plaid.count(checking, day: -3, amount: -450) == 1)
        #expect(try plaid.count(checking, day: -1, amount: -9_000) == 1)
        // Si el banco 3 trae después un segundo café igual el mismo día, es otro de verdad: entra.
        let more = try books.applyPlaidSync(PlaidSyncPage(turn: "2", added: [line("cafe-3b", -3, -450, "Café")]),
                                            to: third, now: plaid.today)
        #expect(more.added == 1)
        #expect(try plaid.count(checking, day: -3, amount: -450) == 2)
    }

    // MARK: 3 · Importar en tiempo lineal

    @Test("Rev5: cada fila importada queda en la empresa de los libros con que se importa, aunque esté abierta otra")
    func rev5ImportedRowsKeepTheirCompany() throws {
        let savedDefaults = ActiveCompany.defaults
        ActiveCompany.defaults = UserDefaults(suiteName: "rev5-importar-\(UUID())")!
        let savedLimit = Bookkeeper.companyLimit
        Bookkeeper.companyLimit = CompanyLimits.accountant
        defer { ActiveCompany.defaults = savedDefaults; Bookkeeper.companyLimit = savedLimit }

        let store = try ChirograStore.makeContainer(inMemory: true)
        let context = store.mainContext
        let base = Bookkeeper(context: context, actor: "Pruebas")
        let aID = try base.setUpCompany(legalName: "Empresa A", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US")).id
        let booksA = base.forCompany(aID)
        let checkingA = try #require(try booksA.accounts().first { $0.code == "1010" })
        // El banco de A, con un café que ya estaba (de un archivo) el día -3.
        try booksA.importStatementLines([BankStatementLine(date: plaid.day(-3), amount: -450, details: "Café", externalID: "csv-1")],
                                        source: .csv, into: checkingA)
        let connection = try booksA.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-a", institution: "First Platypus Bank"),
            accounts: [PlaidAccount(id: "a-che", name: "Plaid Checking", mask: "0000", type: "depository", subtype: "checking", current: 0)]),
            now: plaid.today)
        let feed = try #require(try booksA.bankFeeds(of: connection).first)
        try booksA.setBankFeed(feed, account: checkingA, importFrom: plaid.day(-3))

        let bID = try booksA.forNewCompany()
            .setUpCompany(legalName: "Empresa B", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US")).id
        #expect(ActiveCompany.id == bID)
        let open = Bookkeeper(context: context, actor: "Pruebas")
        let checkingB = try #require(try open.accounts().first { $0.code == "1010" })
        #expect(checkingB.companyID == bID)

        let lines = (0..<40).map { BankStatementLine(date: plaid.day(-($0 % 20) - 1), amount: Int64(-100 - $0), details: "Fila \($0)") }
        let inA = try booksA.importStatementLines(lines, source: .csv, into: checkingA)
        let inB = try open.importStatementLines(lines, source: .csv, into: checkingB)
        #expect(inA.imported.count == 40)
        #expect(inA.imported.allSatisfy { $0.companyID == aID })
        #expect(inB.imported.count == 40)
        #expect(inB.imported.allSatisfy { $0.companyID == bID })

        // Plaid, con la empresa abierta B: lo nuevo y el apunte del café repetido, en la del banco (A).
        let summary = try open.applyPlaidSync(PlaidSyncPage(turn: "t", added: [
            PlaidTransaction(id: "p-cafe", accountID: "a-che", date: plaid.plaidDate(-3), amount: -450, name: "Café"),
            PlaidTransaction(id: "p-nuevo", accountID: "a-che", date: plaid.plaidDate(-1), amount: -900, name: "Pago"),
        ]), to: connection, now: plaid.today)
        #expect(summary.added == 1)
        #expect(summary.duplicates == 1)
        let plaidSource = BankSourceKind.plaid.rawValue
        let fromPlaid = try context.fetch(FetchDescriptor<BankTransaction>(predicate: #Predicate { $0.sourceRaw == plaidSource }))
        #expect(fromPlaid.count == 2)
        #expect(fromPlaid.allSatisfy { $0.companyID == aID })
        #expect(fromPlaid.contains { $0.isOverlapMark })
    }

    /// Segundos de la más rápida de tres vueltas de `body` (cada una en unos libros nuevos): lo que tarda, sin las
    /// pausas del sistema.
    func fastest(_ body: () throws -> Double) rethrows -> Double {
        min(try body(), try body(), try body())
    }

    func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    /// Unos libros nuevos con su empresa y su cuenta de cheques.
    func freshBooks() throws -> (ModelContainer, Bookkeeper, Account) {
        let store = try ChirograStore.makeContainer(inMemory: true)
        let books = Bookkeeper(context: store.mainContext, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Medida LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        return (store, books, try #require(try books.accounts().first { $0.code == "1010" }))
    }

    /// Lo que tarda importar `rows` filas de un archivo.
    func importSeconds(rows: Int) throws -> Double {
        let (store, books, checking) = try freshBooks()
        let lines = (0..<rows).map {
            BankStatementLine(date: plaid.day(-($0 % 300) - 1), amount: Int64(-100 - $0), details: "Fila \($0)", externalID: "f-\($0)")
        }
        let elapsed = try ContinuousClock().measure {
            let result = try books.importStatementLines(lines, source: .csv, into: checking, applyRules: false)
            #expect(result.imported.count == rows)
        }
        withExtendedLifetime(store) {}
        return seconds(elapsed)
    }

    /// Lo que tarda una página de Plaid de `rows` movimientos que ya trajo un archivo el mismo día: todos quedan como
    /// apuntes del traslape.
    func overlapSeconds(rows: Int) throws -> Double {
        let (store, books, checking) = try freshBooks()
        try books.importStatementLines((0..<rows).map {
            BankStatementLine(date: plaid.day(-3), amount: Int64(-100 - $0), details: "Archivo \($0)", externalID: "f-\($0)")
        }, source: .csv, into: checking, applyRules: false)
        let connection = try books.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-m", institution: "First Platypus Bank"),
            accounts: [PlaidAccount(id: "a-che", name: "Plaid Checking", mask: "0000", type: "depository", subtype: "checking", current: 0)]),
            now: plaid.today)
        try books.setBankFeed(try #require(try books.bankFeeds(of: connection).first), account: checking, importFrom: plaid.day(-3))
        let page = PlaidSyncPage(turn: "t", added: (0..<rows).map {
            PlaidTransaction(id: "p-\($0)", accountID: "a-che", date: plaid.plaidDate(-3), amount: Int64(-100 - $0), name: "Banco \($0)")
        })
        let elapsed = try ContinuousClock().measure {
            let summary = try books.applyPlaidSync(page, to: connection, now: plaid.today)
            #expect(summary.duplicates == rows)
        }
        withExtendedLifetime(store) {}
        return seconds(elapsed)
    }

    /// Seis veces más filas tardan unas seis veces más (con el cuadrado, unas veinte: 3.000 filas, 12 s en vez de medio).
    /// El umbral, a medio camino, no depende de lo rápida que sea la máquina.
    @Test("Rev5: importar 3.000 filas de un archivo tarda lo que sus filas, no su cuadrado")
    func rev5ImportIsLinear() throws {
        let small = try fastest { try importSeconds(rows: 500) }
        let large = try fastest { try importSeconds(rows: 3_000) }
        #expect(large / small < 12, "500 filas: \(small) s; 3.000 filas: \(large) s")
    }

    /// Libros nuevos con una regla automática que registra en gastos toda salida que diga «Fila».
    func booksWithAutoRule() throws -> (ModelContainer, Bookkeeper, Account, Account) {
        let (store, books, checking) = try freshBooks()
        let expense = try #require(try books.accounts().first { $0.subtype == .operatingExpense })
        try books.saveBankRule(BankRuleInput(name: "Fila", matchText: "Fila", amountSign: .outflow, targetAccountID: expense.id,
                                             autoApply: true))
        return (store, books, checking, expense)
    }

    /// `count` salidas de Plaid desde la número `from` (ids y días distintos).
    func ruleLines(from: Int, count: Int) -> [BankStatementLine] {
        (from..<(from + count)).map {
            BankStatementLine(date: plaid.day(-($0 % 300) - 1), amount: Int64(-100 - $0), details: "Fila \($0)", externalID: "p-\($0)")
        }
    }

    @Test("Rev5: la regla automática registra por tandas; si uno falla, los demás quedan registrados y guardados")
    func rev5AutoRuleBatchesKeepOthers() throws {
        let (store, books, checking, expense) = try booksWithAutoRule()
        // Uno con fecha de un periodo cerrado: no se puede registrar. Va en la segunda tanda.
        try books.closeBooks(through: plaid.day(-250))
        var lines = ruleLines(from: 0, count: 120)
        lines[70] = BankStatementLine(date: plaid.day(-260), amount: -7_000, details: "Fila cerrada", externalID: "p-cerrada")
        let result = try books.importStatementLines(lines, source: .plaid, into: checking)
        #expect(result.imported.count == 120)
        #expect(result.autoApplied.count == 119)
        #expect(result.failures.count == 1)
        let failed = try #require(result.failures.first?.transaction)
        #expect(failed.externalID == "p-cerrada")
        #expect(failed.status == .toReview)
        #expect(failed.categoryAccountID == expense.id)
        // Todo guardado: cada registrado con su gasto y su asiento, sin números repetidos.
        #expect(!store.mainContext.hasChanges)
        #expect(result.autoApplied.allSatisfy { $0.status == .categorized && $0.matchedEntryID != nil })
        #expect(try books.bankInbox().map(\.externalID) == ["p-cerrada"])
        let entries = try store.mainContext.fetch(FetchDescriptor<JournalEntry>())
        #expect(Set(entries.map(\.number)).count == entries.count)
        #expect(try store.mainContext.fetchCount(FetchDescriptor<Expense>()) == 119)
        let byEntry = Set(result.autoApplied.compactMap(\.matchedEntryID))
        #expect(byEntry.count == 119)
        #expect(entries.filter { byEntry.contains($0.id) }.allSatisfy { $0.companyID == checking.companyID })
    }

    @Test("Rev5: la copia que registra por tandas no guarda hasta el final de la tanda y no presta su empresa a otra")
    func rev5BatchCopyStaysInItsCompany() throws {
        let savedDefaults = ActiveCompany.defaults
        ActiveCompany.defaults = UserDefaults(suiteName: "rev5-tandas-\(UUID())")!
        let savedLimit = Bookkeeper.companyLimit
        Bookkeeper.companyLimit = CompanyLimits.accountant
        defer { ActiveCompany.defaults = savedDefaults; Bookkeeper.companyLimit = savedLimit }

        let store = try ChirograStore.makeContainer(inMemory: true)
        let books = Bookkeeper(context: store.mainContext, actor: "Pruebas")
        let aID = try books.setUpCompany(legalName: "Empresa A", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US")).id
        let checkingA = try #require(try books.forCompany(aID).accounts().first { $0.code == "1010" })
        let bID = try books.forCompany(aID).forNewCompany()
            .setUpCompany(legalName: "Empresa B", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US")).id
        let booksA = books.forCompany(aID)
        var seen: [Bool] = []
        let result = booksA.inSaveBatches([1, 2, 3], size: 2) { batch, item in
            #expect(try batch.account(id: checkingA.id) === checkingA)
            #expect(try batch.forCompany(bID).account(id: checkingA.id) == nil)
            batch.audit("Company", aID, "prueba", "Tanda \(item)")
            try batch.saveOrRollback()
            seen.append(store.mainContext.hasChanges)
        }
        #expect(result.done == [1, 2, 3])
        #expect(result.failures.isEmpty)
        // Dentro de la tanda queda sin guardar; al terminar, todo guardado.
        #expect(seen == [true, true, true])
        #expect(!store.mainContext.hasChanges)
    }

    /// Milisegundos por fila de importar 100 filas que la regla automática registra (la más rápida de tres tandas
    /// seguidas), en libros que ya tienen `before` movimientos registrados así.
    func ruleMillisecondsPerRow(after before: Int) throws -> Double {
        let (store, books, checking, _) = try booksWithAutoRule()
        var next = 0
        while next < before {
            let count = min(500, before - next)
            #expect(try books.importStatementLines(ruleLines(from: next, count: count), source: .plaid, into: checking)
                .autoApplied.count == count)
            next += count
        }
        var best = Double.infinity
        for _ in 0..<3 {
            let lines = ruleLines(from: next, count: 100)
            next += 100
            var applied = 0
            let elapsed = try ContinuousClock().measure {
                applied = try books.importStatementLines(lines, source: .plaid, into: checking).autoApplied.count
            }
            #expect(applied == 100)
            best = min(best, seconds(elapsed) * 1_000 / 100)
        }
        withExtendedLifetime(store) {}
        return best
    }

    /// Lo que cuesta registrar cada fila no puede depender mucho de lo ya registrado: guardando una a una, con 1.200
    /// registradas cada fila costaba unas cuatro veces más que en unos libros nuevos (y seguía subiendo: 3.000 filas,
    /// medio minuto). El umbral compara la misma máquina consigo misma.
    @Test("Rev5: con una regla automática, cada fila cuesta casi lo mismo con 1.200 ya registradas que con ninguna")
    func rev5AutoRuleIsLinear() throws {
        let empty = try ruleMillisecondsPerRow(after: 0)
        let full = try ruleMillisecondsPerRow(after: 1_200)
        #expect(full / empty < 2.5, "por fila: \(empty) ms en libros nuevos; \(full) ms con 1.200 registradas")
    }

    @Test("Rev5: una página de Plaid de 3.000 movimientos repetidos tarda lo que sus filas, no su cuadrado")
    func rev5OverlapIsLinear() throws {
        let small = try fastest { try overlapSeconds(rows: 500) }
        let large = try fastest { try overlapSeconds(rows: 3_000) }
        #expect(large / small < 12, "500 apuntes: \(small) s; 3.000 apuntes: \(large) s")
    }
}
