#if DEBUG
import ChirograCore
import ChirograData
import Foundation
import SwiftData
import SwiftUI

/// Argumentos de QA de Banca (solo Debug, docs/REDISEÑO-NATIVO.md §5), para llegar a cada pantalla sin ratón:
/// `-qa.importar <ruta>` abre «Importar movimientos» con ese archivo (`-qa.importarAuto 1` además importa);
/// `-qa.revisar N` abre «Revisar transacción» del N.º por revisar (`-qa.revisarModo emparejar|categorizar|regla`,
/// `-qa.revisarCategoria 1` elige la primera categoría); `-qa.aceptarSugeridas 1`; `-qa.bandeja 1` y `-qa.reglas 1`
/// abren la bandeja completa y las reglas en el iPhone; `-qa.reglaNueva 1`; `-qa.conciliar N` abre la conciliación de la
/// N.ª cuenta de banco o tarjeta, con `-qa.conciliarFecha AAAA-MM-DD`, `-qa.conciliarSaldo <centavos>`,
/// `-qa.conciliarEmpezar 1`, `-qa.conciliarMarcar todas`, `-qa.conciliarCuadrar 1` y `-qa.conciliarTerminar 1`.
@MainActor
enum QABanking {
    private static var defaults: UserDefaults { .standard }
    /// La hoja de importar ya importó el archivo de QA (o se cerró): no se vuelve a abrir. No basta con leerlo una vez:
    /// al arrancar, la app se rehace (empresa activa) y la primera hoja se pierde con la vista.
    static var importHandled = false
    /// El archivo de `-qa.importar` que espera una hoja de importar (la del iPad lo recoge al abrirse).
    static var pendingImport: BankImportFile?

    /// El archivo de `-qa.importar`, hasta que una hoja lo importe.
    static var importFile: BankImportFile? {
        guard !importHandled, let path = defaults.string(forKey: "qa.importar"),
              let data = FileManager.default.contents(atPath: path) else { return nil }
        return BankImportFile(name: URL(fileURLWithPath: path).lastPathComponent, data: data)
    }

    static var reviewIndex: Int? {
        defaults.object(forKey: "qa.revisar") == nil ? nil : defaults.integer(forKey: "qa.revisar")
    }

    static var reconcileIndex: Int? {
        defaults.object(forKey: "qa.conciliar") == nil ? nil : defaults.integer(forKey: "qa.conciliar")
    }

    static var statementBalance: Int64? {
        defaults.object(forKey: "qa.conciliarSaldo") == nil ? nil : Int64(defaults.integer(forKey: "qa.conciliarSaldo"))
    }

    static var statementDate: Date? {
        guard let text = defaults.string(forKey: "qa.conciliarFecha") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: text)
    }

    static var opensInbox: Bool { defaults.bool(forKey: "qa.bandeja") }
    static var opensRules: Bool { defaults.bool(forKey: "qa.reglas") }
    /// `-qa.bancaFinal 1`: Banca baja sola a la tarjeta «Por revisar» (para las capturas, sin desplazar a mano).
    static var startsAtBottom: Bool { defaults.bool(forKey: "qa.bancaFinal") }

    /// `-qa.logosEjemplo 1` (con `-qa.muestra 1`): movimientos «del banco» con logos reales de Plaid y categorías, para
    /// ver la página «6 · Logos de los comercios» del canvas sin un banco conectado.
    static func addSampleLogos(_ context: ModelContext) {
        guard defaults.bool(forKey: "qa.logosEjemplo") else { return }
        let books = Bookkeeper(context: context, actor: "QA")
        guard let checking = try? books.accounts().first(where: { $0.subtype == .bank && !$0.isArchived }) else { return }
        let cdn = "https://plaid-merchant-logos.plaid.com/"
        let today = Calendar.current.startOfDay(for: .now)
        func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: today) ?? today }
        let lines = [
            BankStatementLine(date: day(0), amount: -1_462, details: "Starbucks", payee: "Starbucks", memo: "STARBUCKS STORE 1042",
                              externalID: "qa-logo-1", merchantLogoURL: cdn + "starbucks_956.png", merchantCategory: "FOOD_AND_DRINK"),
            BankStatementLine(date: day(0), amount: -5_210, details: "Uber", payee: "Uber", memo: "UBER *TRIP HELP.UBER.COM",
                              externalID: "qa-logo-2", merchantLogoURL: cdn + "uber_1060.png", merchantCategory: "TRANSPORTATION"),
            BankStatementLine(date: day(-1), amount: -48_900, details: "United Airlines", payee: "United Airlines", memo: "UNITED 0162345678901",
                              externalID: "qa-logo-3", merchantLogoURL: cdn + "united_airlines_1065.png", merchantCategory: "TRAVEL"),
            BankStatementLine(date: day(-1), amount: -899, details: "McDonald's", payee: "McDonald's", memo: "MCDONALD'S F12345",
                              externalID: "qa-logo-4", merchantLogoURL: cdn + "mcdonalds_619.png", merchantCategory: "FOOD_AND_DRINK"),
            BankStatementLine(date: day(-2), amount: -2_340, details: "Tacos El Güero", payee: "Tacos El Güero", memo: "TACOS EL GUERO",
                              externalID: "qa-logo-5", merchantCategory: "FOOD_AND_DRINK"),
            BankStatementLine(date: day(-2), amount: -30_000, details: "ZELLE TO MARIA LOPEZ", externalID: "qa-logo-6",
                              merchantCategory: "TRANSFER_OUT"),
            BankStatementLine(date: day(-3), amount: -65_000, details: "CHECK 1044", checkNumber: "1044", externalID: "qa-logo-7"),
            BankStatementLine(date: day(-4), amount: -1_200, details: "MONTHLY SERVICE FEE", externalID: "qa-logo-8",
                              merchantCategory: "BANK_FEES"),
            BankStatementLine(date: day(-5), amount: 124_050, details: "SQUARE INC DEPOSIT", externalID: "qa-logo-9",
                              merchantCategory: "INCOME"),
            BankStatementLine(date: day(-6), amount: -4_118, details: "DEBIT CARD PURCHASE 4471", externalID: "qa-logo-10"),
            BankStatementLine(date: day(-7), amount: -1_299, details: "NETFLIX.COM", payee: "Netflix",
                              externalID: "qa-logo-11", merchantLogoURL: "https://example.com/netflix.png", merchantCategory: "ENTERTAINMENT"),
        ]
        // Una regla con un comercio que trae logo, para ver la placa en Reglas.
        if let fuel = try? books.accounts().first(where: { $0.code == "6050" }) {
            _ = try? books.saveBankRule(BankRuleInput(name: "Uber", matchText: "uber", amountSign: .outflow, targetAccountID: fuel.id))
        }
        _ = try? books.importStatementLines(lines, source: .plaid, into: checking)
    }

    /// `-qa.saltados 1` (con `-qa.muestra 1`): un banco «reconectado» sin red, con dos movimientos saltados por repetidos
    /// (revisión externa del 10-dic, 3): un archivo trajo «STARBUCKS» de $5 y el banco solo trae «Uber» de $5 ese día, y
    /// lo mismo con un cheque. Con `-qa.pestana banking -qa.bancoBancos 1 -qa.bancoDetalle 1 -qa.bancoAcceso sinsesion`
    /// se abre su detalle sin hablar con el servidor; `-qa.bancoSaltados 1` abre además la lista, y con `2` también la
    /// pregunta de traer el primero.
    static func addSkippedSample(_ context: ModelContext) {
        guard defaults.bool(forKey: "qa.saltados") else { return }
        let books = Bookkeeper(context: context, actor: "QA")
        guard let checking = try? books.accounts().first(where: { $0.subtype == .bank && !$0.isArchived }) else { return }
        let today = Calendar.current.startOfDay(for: .now)
        func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: today) ?? today }
        func plaidDay(_ offset: Int) -> String {
            let parts = Calendar.current.dateComponents([.year, .month, .day], from: day(offset))
            return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
        do {
            try books.importStatementLines([
                BankStatementLine(date: day(-3), amount: -500, details: "STARBUCKS STORE 1042", externalID: "qa-csv-1"),
                BankStatementLine(date: day(-4), amount: -12_000, details: "CHECK 1043", externalID: "qa-csv-2"),
            ], source: .csv, into: checking)
            let connection = try books.addBankConnection(PlaidConnectResult(
                connection: PlaidConnectionInfo(id: "qa-saltados", institution: "First Platypus Bank"),
                accounts: [PlaidAccount(id: "qa-che", name: "Plaid Checking", mask: "0000", type: "depository",
                                        subtype: "checking", current: 11_000)]))
            guard let feed = try books.bankFeeds(of: connection).first else { return }
            try books.setBankFeed(feed, account: checking, importFrom: day(-4))
            let cdn = "https://plaid-merchant-logos.plaid.com/"
            try books.applyPlaidSync(PlaidSyncPage(turn: "qa", added: [
                PlaidTransaction(id: "qa-uber", accountID: "qa-che", date: plaidDay(-3), amount: -500, name: "Uber",
                                 merchant: "Uber", logoURL: cdn + "uber_1060.png", category: "TRANSPORTATION"),
                PlaidTransaction(id: "qa-zelle", accountID: "qa-che", date: plaidDay(-4), amount: -12_000, name: "Zelle to Ana Ruiz",
                                 category: "TRANSFER_OUT"),
                PlaidTransaction(id: "qa-hoy", accountID: "qa-che", date: plaidDay(0), amount: -1_462, name: "Starbucks",
                                 merchant: "Starbucks", logoURL: cdn + "starbucks_956.png", category: "FOOD_AND_DRINK"),
            ]), to: connection)
        } catch {
            print("QA saltados: fallo \(error)")
        }
    }

    static var skippedStep: Int { defaults.integer(forKey: "qa.bancoSaltados") }
}

/// `-qa.bancaFinal 1`: lleva la lista de Banca hasta el final de «Por revisar» («Ver los N movimientos») al abrir.
struct QABankingScrollsToInbox: ViewModifier {
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.task {
                guard QABanking.startsAtBottom else { return }
                // Dos veces: la lista calcula sobre la marcha la altura de lo que aún no se ve.
                for _ in 0..<2 {
                    try? await Task.sleep(for: .seconds(1))
                    proxy.scrollTo("banking.inbox.more", anchor: .bottom)
                }
            }
        }
    }
}
#endif
