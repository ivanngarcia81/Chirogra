import ChirograCore
import ChirograData
import Foundation
import SwiftData
import Testing
@testable import ChirograUI

/// Revisión 5 (9-dic): el Mac reconoce un banco ya conectado antes de canjearlo (`terminar-navegador` con
/// `canjear: false`), y los topes nuevos del servidor tienen su error y su texto.
@MainActor
@Suite("Banco: revisión 5 (pantallas)")
struct Rev5PlaidScreenTests {
    let container: ModelContainer
    let books: Bookkeeper

    init() throws {
        container = try ChirograStore.makeContainer(inMemory: true)
        books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Sparkle Cleaning LLC", entityType: .llc, state: "TX",
                                   locale: Locale(identifier: "es_US"))
    }

    func state(_ json: String) throws -> BankServer.BrowserState {
        try BankServer.browserState(from: Data(json.utf8))
    }

    func failure(_ code: String) -> BankServerError {
        BankServer.failure(from: Data(#"{"error":"\#(code)"}"#.utf8))
    }

    /// Un banco ya conectado («First Platypus Bank», cuenta ••0000).
    func connected() throws -> BankConnection {
        try books.addBankConnection(PlaidConnectResult(
            connection: PlaidConnectionInfo(id: "c-1", institution: "First Platypus Bank"),
            accounts: [PlaidAccount(id: "a-che", name: "Plaid Checking", mask: "0000", type: "depository", subtype: "checking", current: 0)]),
            now: Date())
    }

    // MARK: 2 · Mac: `terminar-navegador` sin canjear

    @Test("Rev5: el servidor nuevo contesta con el public_token sin canjear: la app lo lee como el iPhone a LinkKit")
    func rev5BrowserLinked() throws {
        let linked = try state(#"""
            {"listo":true,"public_token":"public-sandbox-1","institucion":"First Platypus Bank","institucion_id":"ins_109508",
             "mascaras":["0000",null,"1111"]}
            """#)
        guard case .linked(let success) = linked else {
            Issue.record("Esperaba .linked, llegó \(linked)")
            return
        }
        #expect(success == PlaidLinkSuccess(publicToken: "public-sandbox-1", institution: "First Platypus Bank",
                                            masks: ["0000", "1111"]))
        // Sin el nombre del banco (Plaid no lo dio): vacío, y entonces se conecta (no hay con qué compararlo).
        guard case .linked(let unnamed) = try state(#"{"listo":true,"public_token":"public-2","institucion":null,"mascaras":[]}"#)
        else {
            Issue.record("Esperaba .linked sin banco")
            return
        }
        #expect(unnamed.institution.isEmpty)
        #expect(unnamed.masks.isEmpty)
    }

    @Test("Rev5: lo demás de terminar-navegador sigue igual, también la conexión entera del servidor de antes")
    func rev5BrowserOtherStates() throws {
        guard case .waiting = try state(#"{"listo":false}"#) else { Issue.record("Esperaba .waiting"); return }
        guard case .cancelled = try state(#"{"listo":true,"cancelada":true}"#) else { Issue.record("Esperaba .cancelled"); return }
        // Volver a entrar: `conexion` es solo el id.
        guard case .reconnected = try state(#"{"listo":true,"cancelada":false,"conexion":"c-1"}"#) else {
            Issue.record("Esperaba .reconnected")
            return
        }
        // El servidor desplegado hoy (sin `canjear`) lo canjea y contesta con la conexión entera.
        let old = try state(#"""
            {"listo":true,"conexion":{"id":"c-9","empresa":null,"institucion":"First Platypus Bank","estado":"activa",
             "error":null,"historial":"trayendo","creada":"2026-12-09T12:00:00Z","sincronizada":null,"cuentas_nuevas":false},
             "logo":"","color":"","cuentas":[{"id":"a-1","nombre":"Plaid Checking","oficial":"","mascara":"0000",
             "tipo":"depository","subtipo":"checking","moneda":"USD","saldo":11000,"disponible":null,"limite":null}]}
            """#)
        guard case .connected(let result) = old else {
            Issue.record("Esperaba .connected, llegó \(old)")
            return
        }
        #expect(result.connection.id == "c-9")
        #expect(result.accounts.map(\.mask) == ["0000"])
    }

    @Test("Rev5: tras Plaid, la misma decisión en el iPhone y el Mac: volver a entrar, ya conectado o conectar")
    func rev5LinkNext() throws {
        let existing = try connected()
        let feeds = try books.bankFeeds()
        let same = PlaidLinkSuccess(publicToken: "public-1", institution: "First Platypus Bank", masks: ["0000"])
        let other = PlaidLinkSuccess(publicToken: "public-2", institution: "Otro banco", masks: ["0000"])
        // Ventana para volver a entrar: siempre volver a entrar.
        #expect(BankLinkNext.after(same, linkToken: "link-1", updating: existing, connections: [existing], feeds: feeds)
                == .reconnected(existing))
        // Ese banco ya está: no se canjea.
        #expect(BankLinkNext.after(same, linkToken: "link-1", updating: nil, connections: [existing], feeds: feeds)
                == .alreadyConnected(existing))
        // Otro banco, o el mismo sin bancos vivos que esta cuenta pueda tocar: se conecta con el link_token de la ventana.
        #expect(BankLinkNext.after(other, linkToken: "link-1", updating: nil, connections: [existing], feeds: feeds)
                == .connect(linkToken: "link-1", publicToken: "public-2"))
        #expect(BankLinkNext.after(same, linkToken: "link-1", updating: nil, connections: [], feeds: feeds)
                == .connect(linkToken: "link-1", publicToken: "public-1"))
        // Desconectado ya no cuenta.
        try books.disconnectBankConnection(existing)
        #expect(BankLinkNext.after(same, linkToken: "link-1", updating: nil, connections: [existing], feeds: feeds)
                == .connect(linkToken: "link-1", publicToken: "public-1"))
    }

    // MARK: 4 · Topes del servidor

    @Test("Rev5: los topes del servidor: por banco, por persona en 30 días y de la prueba gratis; el de hoy ya no existe")
    func rev5LimitErrors() {
        #expect(failure("limite_extractos") == .statementsLimit)
        #expect(failure("limite_mensual") == .monthlyLimit)
        #expect(failure("limite_prueba") == .trialLimit)
        #expect(failure("limite_conexiones") == .connectionsLimit)
        #expect(failure("tope") == .limit)
        #expect(failure("limite_diario") == .server)
        #expect(BankServer.failure(from: Data("no es json".utf8)) == .server)
    }

    @Test("Rev5: cada tope tiene su texto y su etiqueta, con «el último mes» que cuenta el servidor (31 días)")
    func rev5LimitTexts() {
        let perBank = BankText.message(for: BankServerError.statementsLimit)
        let monthly = BankText.message(for: BankServerError.monthlyLimit)
        let trial = BankText.message(for: BankServerError.trialLimit)
        #expect(perBank.contains("el último mes"))
        #expect(!perBank.contains("este mes"))
        #expect(monthly.contains("el último mes"))
        #expect(trial.contains("2 bancos") && trial.contains("2 extractos"))
        #expect(Set([perBank, monthly, trial, BankText.message(for: BankServerError.connectionsLimit)]).count == 4)
        for text in [perBank, monthly, trial] {
            #expect(!text.contains("mañana") && !text.contains("hoy"))
            #expect(text != BankText.message(for: BankServerError.server))
        }
        #expect(BankStatementLimit.status(for: .statementsLimit) == "Tope de este banco")
        #expect(BankStatementLimit.status(for: .monthlyLimit) == "Tope de extractos")
        #expect(BankStatementLimit.status(for: .trialLimit) == "Tope de la prueba")
    }

    // MARK: «Aceptar sugeridas» por tandas

    func day(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: Date()))!
    }

    @Test("Rev5: «Aceptar sugeridas» con varias tandas registra todas; la que no se puede no se lleva a las demás")
    func rev5AcceptAllInBatches() throws {
        let checking = try #require(try books.accounts().first { $0.code == "1010" })
        let expense = try #require(try books.accounts().first { $0.subtype == .operatingExpense })
        // Una regla que solo propone la cuenta: la registra «Aceptar sugeridas».
        try books.saveBankRule(BankRuleInput(name: "Fila", matchText: "Fila", amountSign: .outflow, targetAccountID: expense.id))
        try books.closeBooks(through: day(-250))
        var lines = (0..<120).map {
            BankStatementLine(date: day(-($0 % 200) - 1), amount: Int64(-100 - $0), details: "Fila \($0)", externalID: "p-\($0)")
        }
        // Con fecha de un periodo cerrado: no se puede registrar.
        lines[70] = BankStatementLine(date: day(-260), amount: -7_000, details: "Fila cerrada", externalID: "p-cerrada")
        try books.importStatementLines(lines, source: .plaid, into: checking)
        let pending = try books.bankInbox()
        #expect(pending.count == 120)
        #expect(pending.allSatisfy { $0.categoryAccountID == expense.id })

        let inbox = BankInboxContext(books: books, accounts: try books.accounts(), invoices: [], bills: [])
        let result = BankReview.acceptAll(pending, context: inbox)
        #expect(result.accepted == 119)
        #expect(result.error != nil)
        #expect(try books.bankInbox().map(\.externalID) == ["p-cerrada"])
        #expect(!container.mainContext.hasChanges)
        #expect(try container.mainContext.fetchCount(FetchDescriptor<Expense>()) == 119)
        let entries = try container.mainContext.fetch(FetchDescriptor<JournalEntry>())
        #expect(Set(entries.map(\.number)).count == entries.count)
    }
}
