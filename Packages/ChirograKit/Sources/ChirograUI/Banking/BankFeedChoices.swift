import ChirograCore
import ChirograData
import SwiftData
import SwiftUI

// MARK: - Adónde va cada cuenta del banco (canvas `Cuentas`, `CuentasMenu` y `BancoDetalle`)
//
// Las tarjetas de cada cuenta que compartió el banco: «Va a» (una cuenta de los libros que cuadra, «Crear cuenta nueva»
// o «No traer»), el nombre de la nueva y «Traer desde», con la sugerencia explicada. Al conectar se guardan todas con
// «Listo»; en el detalle de un banco, cada cambio se guarda al momento.

@MainActor @Observable
final class BankFeedChoices {
    enum Choice: Hashable {
        case skip
        case new
        case account(UUID)
    }

    let connection: BankConnection
    /// En el detalle de un banco: cada cambio se guarda al momento.
    let autosave: Bool
    private(set) var feeds: [BankFeed] = []
    var choices: [UUID: Choice] = [:]
    var dates: [UUID: Date] = [:]
    var names: [UUID: String] = [:]
    /// Lo que sugiere la app para cada cuenta (para la pista «Sugerida · …»).
    private(set) var suggested: [UUID: Choice] = [:]
    /// La cuenta con el menú «Va a» abierto.
    var open: UUID?
    var errorMessage: String?

    /// Solo estas cuentas del banco («Elige las cuentas nuevas», canvas 5.3).
    let only: Set<UUID>?
    /// En el detalle: un cambio que necesita volver a traer el historial (traer una cuenta que no se traía o «Traer
    /// desde» más atrás). Lo mira la pantalla para pedirlo.
    private(set) var refetchRequests = 0

    init(connection: BankConnection, autosave: Bool, only: Set<UUID>? = nil) {
        self.connection = connection
        self.autosave = autosave
        self.only = only
    }

    var broughtCount: Int { feeds.filter { (choices[$0.id] ?? .skip) != .skip }.count }

    func load(books: Bookkeeper, isNew: Bool) {
        feeds = ((try? books.bankFeeds(of: connection)) ?? []).filter { only?.contains($0.id) ?? true }
        for feed in feeds where choices[feed.id] == nil {
            let suggestion = try? books.suggestedLedgerAccount(for: feed)
            if let id = feed.accountID {
                choices[feed.id] = .account(id)
                dates[feed.id] = feed.importFrom
                if let suggestion { suggested[feed.id] = .account(suggestion.id) }
            } else if !isNew {
                choices[feed.id] = .skip
                dates[feed.id] = (try? books.suggestedImportStart(for: nil)) ?? feed.importFrom
            } else if let suggestion, !feeds.contains(where: { $0.id != feed.id && choices[$0.id] == .account(suggestion.id) }) {
                choices[feed.id] = .account(suggestion.id)
                suggested[feed.id] = .account(suggestion.id)
                dates[feed.id] = (try? books.suggestedImportStart(for: suggestion, excluding: feed)) ?? feed.importFrom
            } else {
                choices[feed.id] = .new
                suggested[feed.id] = .new
                dates[feed.id] = (try? books.suggestedImportStart(for: nil)) ?? feed.importFrom
            }
        }
    }

    func pick(_ choice: Choice, for feed: BankFeed, books: Bookkeeper) {
        choices[feed.id] = choice
        let account: Account? = if case .account(let id) = choice { try? books.account(id: id) } else { nil }
        if let account, account.id == feed.accountID {
            // La cuenta a la que ya va: se queda su «Traer desde» (revisión 3: se adelantaba hasta hoy).
            dates[feed.id] = feed.importFrom
        } else if choice != .skip {
            dates[feed.id] = (try? books.suggestedImportStart(for: account, excluding: feed)) ?? feed.importFrom
        }
        open = nil
        if autosave { save(feed, books: books) }
    }

    func setDate(_ date: Date, for feed: BankFeed, books: Bookkeeper) {
        dates[feed.id] = date
        if autosave { save(feed, books: books) }
    }

    /// Guarda todas (al conectar, «Listo»). `false` si algo falló (el motivo queda en `errorMessage`).
    @discardableResult
    func saveAll(books: Bookkeeper) -> Bool {
        for feed in feeds where !save(feed, books: books) { return false }
        return true
    }

    @discardableResult
    private func save(_ feed: BankFeed, books: Bookkeeper) -> Bool {
        let date = dates[feed.id] ?? feed.importFrom
        let wasBrought = feed.accountID != nil
        let previousStart = feed.importFrom
        defer {
            // Lo de antes ya pasó por la sincronización sin entrar: hay que volver a traerlo.
            if autosave, feed.accountID != nil, !wasBrought || feed.importFrom < previousStart { refetchRequests += 1 }
        }
        do {
            switch choices[feed.id] ?? .skip {
            case .skip:
                try books.setBankFeed(feed, account: nil, importFrom: date)
            case .new:
                let name = (names[feed.id] ?? "").trimmingCharacters(in: .whitespaces)
                let account = try books.createLedgerAccount(for: feed, name: name.isEmpty ? nil : name)
                try books.setBankFeed(feed, account: account, importFrom: date)
                // Ya existe: lo que siga cambiando va a esa cuenta, no a otra nueva.
                choices[feed.id] = .account(account.id)
            case .account(let id):
                try books.setBankFeed(feed, account: books.account(id: id), importFrom: date)
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}

/// Las tarjetas de cada cuenta del banco.
struct BankFeedCards: View {
    @Bindable var model: BankFeedChoices
    /// Detalle de un banco: el saldo «según el banco» a la derecha (al conectar va junto al tipo).
    var balanceOnRight = false
    /// Sin sesión en este aparato, o de otra cuenta (canvas `BancoSinSesion`, `BancoOtro`): «Va a» y «Trae desde» se
    /// ven en gris, sin poder cambiarlos.
    var readOnly = false
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @CompanyQuery(sort: \BankFeed.createdAt) private var allFeeds: [BankFeed]

    var body: some View {
        ForEach(model.feeds) { feed in
            card(feed)
        }
    }

    private var books: Bookkeeper { Bookkeeper(context: modelContext) }
    private var wording: BankFeedWording {
        BankFeedWording(model: model, accounts: accounts, allFeeds: allFeeds, books: books)
    }

    private func card(_ feed: BankFeed) -> some View {
        let choice = model.choices[feed.id] ?? .skip
        let isOpen = model.open == feed.id
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                IconTile(systemImage: feed.isCreditCard ? "creditcard" : "building.columns", foreground: Palette.surface2,
                         symbol: Palette.ink)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: feed.displayName).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                    Text(verbatim: balanceOnRight ? wording.kind(of: feed) : wording.detail(of: feed)).font(.footnote).foregroundStyle(Palette.ink2)
                }
                Spacer(minLength: 8)
                // En la tarjeta, lo que se debe en positivo, como lo dice el banco (canvas `FichaTarjeta`).
                if balanceOnRight, choice != .skip, let balance = feed.currentBalance {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(Money(minorUnits: balance).formatted()).monospacedDigit().foregroundStyle(Palette.ink)
                        Text("según el banco").font(.footnote).foregroundStyle(Palette.ink2)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
            .opacity(choice == .skip ? 0.55 : 1)
            .accessibilityElement(children: .combine)

            if readOnly {
                cardRow {
                    HStack(spacing: 10) {
                        Text("Va a").foregroundStyle(Palette.ink)
                        Spacer(minLength: 8)
                        Text(verbatim: choice == .skip ? String(localized: "No se trae") : wording.label(of: choice))
                            .foregroundStyle(Palette.ink2).lineLimit(1)
                    }
                    .frame(minHeight: 48)
                    .accessibilityElement(children: .combine)
                }
                if choice != .skip, let date = model.dates[feed.id] {
                    cardRow {
                        HStack {
                            Text("Trae desde").foregroundStyle(Palette.ink)
                            Spacer(minLength: 8)
                            Text(date.formatted(.appDateTime.day().month(.abbreviated).year())).foregroundStyle(Palette.ink2)
                        }
                        .frame(minHeight: 48)
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                editableRows(feed, choice: choice, isOpen: isOpen)
            }
        }
        .bankCard()
    }

    @ViewBuilder
    private func editableRows(_ feed: BankFeed, choice: BankFeedChoices.Choice, isOpen: Bool) -> some View {
            cardRow {
                Button {
                    withAnimation(.snappy) { model.open = isOpen ? nil : feed.id }
                } label: {
                    HStack(spacing: 10) {
                        Text("Va a").foregroundStyle(Palette.ink)
                        Spacer(minLength: 8)
                        Text(verbatim: wording.label(of: choice)).foregroundStyle(choice == .skip ? Palette.ink2 : Palette.brand)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.medium)).foregroundStyle(Palette.ink2)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(Text(verbatim: wording.label(of: choice)))
            }

            if isOpen {
                menu(for: feed, selected: choice)
                    .padding(.horizontal, 12).padding(.bottom, 12)
                    .transition(.opacity)
            } else {
                if choice == .new {
                    cardRow {
                        HStack(spacing: 10) {
                            Text("Nombre").foregroundStyle(Palette.ink)
                            TextField("Nombre", text: nameBinding(feed))
                                .multilineTextAlignment(.trailing)
                                .foregroundStyle(Palette.ink2)
                                .labelsHidden()
                        }
                        .frame(minHeight: 48)
                    }
                }
                if choice != .skip {
                    cardRow {
                        HStack {
                            Text("Traer desde").foregroundStyle(Palette.ink)
                            Spacer(minLength: 8)
                            DatePicker("Traer desde", selection: dateBinding(feed), in: ...Date(), displayedComponents: .date)
                                .labelsHidden()
                        }
                        .frame(minHeight: 48)
                    }
                    if !model.autosave {
                        Text(verbatim: wording.why(feed, choice: choice))
                            .font(.footnote).foregroundStyle(Palette.ink2)
                            .padding(.horizontal, 16).padding(.bottom, 12)
                    }
                } else if !model.autosave {
                    Text("No entra en tus libros. Puedes traerla después en «Bancos conectados».")
                        .font(.footnote).foregroundStyle(Palette.ink2)
                        .padding(.horizontal, 16).padding(.bottom, 12)
                }
            }
    }

    /// Fila de la tarjeta con la línea de separación arriba, desde el texto.
    private func cardRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.trailing, 12)
            .overlay(alignment: .top) { Rectangle().fill(Palette.separator).frame(height: 0.5) }
            .padding(.leading, 16)
    }

    /// El menú «Va a» abierto (canvas `CuentasMenu`): las cuentas que cuadran, «Crear cuenta nueva» y «No traer», con
    /// la sugerida explicada.
    private func menu(for feed: BankFeed, selected: BankFeedChoices.Choice) -> some View {
        let options = wording.candidates(for: feed).map { BankFeedChoices.Choice.account($0.id) } + [.new, .skip]
        return VStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element) { index, option in
                Button {
                    withAnimation(.snappy) { model.pick(option, for: feed, books: books) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(Palette.brand)
                            .opacity(option == selected ? 1 : 0).frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: wording.label(of: option)).foregroundStyle(Palette.ink)
                            if let hint = wording.hint(for: feed, option: option) {
                                Text(verbatim: hint).font(.footnote).foregroundStyle(Palette.ink2)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .frame(minHeight: 46)
                    .contentShape(Rectangle())
                    .overlay(alignment: .top) { if index > 0 { Rectangle().fill(Palette.separator).frame(height: 0.5) } }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == selected ? .isSelected : [])
            }
        }
        .background(Palette.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func nameBinding(_ feed: BankFeed) -> Binding<String> {
        Binding(get: { model.names[feed.id] ?? (feed.name.isEmpty ? feed.officialName : feed.name) },
                set: { model.names[feed.id] = $0 })
    }

    private func dateBinding(_ feed: BankFeed) -> Binding<Date> {
        Binding(get: { model.dates[feed.id] ?? feed.importFrom }, set: { model.setDate($0, for: feed, books: books) })
    }
}

/// Lo que se dice de cada cuenta del banco: las cuentas de los libros que cuadran, el nombre de cada opción de «Va a»,
/// la sugerencia y por qué (tarjetas del iPhone y del iPad, tabla del Mac).
@MainActor
struct BankFeedWording {
    let model: BankFeedChoices
    let accounts: [Account]
    let allFeeds: [BankFeed]
    let books: Bookkeeper

    /// Cuentas de los libros del mismo tipo (banco o tarjeta) que no reciben ya los movimientos de otra cuenta del banco.
    func candidates(for feed: BankFeed) -> [Account] {
        let subtype: AccountSubtype = feed.isCreditCard ? .creditCard : .bank
        let here = Set(model.feeds.map(\.id))
        // Las de un banco desconectado no ocupan la cuenta: al reconectarlo, sus cuentas vuelven a las de antes. Las de
        // uno de la misma institución que pide volver a entrar, tampoco (la regla de los libros, revisión 3).
        let takenElsewhere = BankFeedRules.takenAccounts(feeds: allFeeds.filter { !here.contains($0.id) },
                                                         connections: (try? books.bankConnections()) ?? [], except: feed)
        let takenHere = Set(model.feeds.filter { $0.id != feed.id }.compactMap { other -> UUID? in
            if case .account(let id) = model.choices[other.id] { return id }
            return nil
        })
        return accounts.filter { $0.subtype == subtype && !$0.isArchived && !takenElsewhere.contains($0.id) && !takenHere.contains($0.id) }
    }

    func label(of choice: BankFeedChoices.Choice) -> String {
        switch choice {
        case .skip: String(localized: "No traer")
        case .new: String(localized: "Crear cuenta nueva")
        case .account(let id): accounts.first { $0.id == id }?.maskedName ?? String(localized: "Cuenta")
        }
    }

    func hint(for feed: BankFeed, option: BankFeedChoices.Choice) -> String? {
        guard model.suggested[feed.id] == option else { return nil }
        switch option {
        case .account(let id):
            let account = accounts.first { $0.id == id }
            return !feed.mask.isEmpty && account?.last4 == feed.mask
                ? String(localized: "Sugerida · mismos últimos dígitos") : String(localized: "Sugerida · mismo nombre")
        case .new: return String(localized: "Sugerida · ninguna de tus cuentas cuadra")
        case .skip: return nil
        }
    }

    /// «Cheques», «Ahorro», «Tarjeta de crédito».
    func kind(of feed: BankFeed) -> String {
        switch (feed.plaidType, feed.plaidSubtype) {
        case ("credit", _): String(localized: "Tarjeta de crédito")
        case (_, "savings"), (_, "money market"), (_, "cd"): String(localized: "Ahorro")
        case (_, "checking"): String(localized: "Cheques")
        default: String(localized: "Cuenta")
        }
    }

    /// «Cheques · saldo $12,480.22»; en la tarjeta, lo que se debe: «Tarjeta de crédito · debes $1,284.10».
    func detail(of feed: BankFeed) -> String {
        guard let amount = feed.currentBalance else { return kind(of: feed) }
        let balance = Money(minorUnits: amount).formatted()
        return feed.isCreditCard ? String(localized: "\(kind(of: feed)) · debes \(balance)")
            : String(localized: "\(kind(of: feed)) · saldo \(balance)")
    }

    /// La sugerencia de «Traer desde», explicada. Si la persona eligió un día anterior a la sugerencia, qué pasa con lo
    /// que ya está en los libros desde entonces (revisión 3).
    func why(_ feed: BankFeed, choice: BankFeedChoices.Choice) -> String {
        let account: Account? = if case .account(let id) = choice { accounts.first { $0.id == id } } else { nil }
        let suggestion = (try? books.suggestedImportStart(for: account, excluding: feed)) ?? feed.importFrom
        let startOfYear = Calendar.current.dateInterval(of: .year, for: .now)?.start ?? suggestion
        if account != nil, !Calendar.current.isDate(suggestion, inSameDayAs: startOfYear),
           let chosen = model.dates[feed.id], Calendar.current.startOfDay(for: chosen) < Calendar.current.startOfDay(for: suggestion) {
            return String(localized: "Hasta el \(suggestion.dayMonth) ya hay movimientos en tus libros: los que coincidan en día e importe no se repiten.")
        }
        if Calendar.current.isDate(suggestion, inSameDayAs: startOfYear) {
            return String(localized: "Sugerido: desde el 1 de enero, para tener \(String(Calendar.current.component(.year, from: suggestion))) completo.")
        }
        return String(localized: "Sugerido: desde el \(suggestion.dayMonth). Lo anterior ya está en tus libros.")
    }

    /// Mac (canvas `MacHoja`, cuentas): la línea bajo cada fila de la tabla, con por qué se sugiere y desde cuándo.
    func line(_ feed: BankFeed, choice: BankFeedChoices.Choice) -> String {
        let suggested = model.suggested[feed.id] == choice
        switch choice {
        case .skip:
            return String(localized: "No entra en tus libros. Puedes traerla después.")
        case .new:
            let typed = (model.names[feed.id] ?? "").trimmingCharacters(in: .whitespaces)
            let created = String(localized: "Se crea «\(typed.isEmpty ? feed.displayName : typed)».")
            return [suggested ? String(localized: "Ninguna de tus cuentas cuadra.") : nil, created, since(feed, choice: choice)]
                .compactMap { $0 }.joined(separator: " ")
        case .account(let id):
            let account = accounts.first { $0.id == id }
            let reason: String? = !suggested ? nil : !feed.mask.isEmpty && account?.last4 == feed.mask
                ? String(localized: "Sugerida por los mismos últimos dígitos.") : String(localized: "Sugerida por el mismo nombre.")
            return [reason, since(feed, choice: choice)].compactMap { $0 }.joined(separator: " ")
        }
    }

    /// «Desde el 1 de enero, para tener 2026 completo.» o «Desde el 15 nov: lo anterior ya está en tus libros.»;
    /// si la persona cambió la fecha, la sugerencia como sugerencia.
    private func since(_ feed: BankFeed, choice: BankFeedChoices.Choice) -> String {
        let account: Account? = if case .account(let id) = choice { accounts.first { $0.id == id } } else { nil }
        let suggestion = (try? books.suggestedImportStart(for: account, excluding: feed)) ?? feed.importFrom
        guard Calendar.current.isDate(model.dates[feed.id] ?? suggestion, inSameDayAs: suggestion) else {
            return why(feed, choice: choice)
        }
        let startOfYear = Calendar.current.dateInterval(of: .year, for: .now)?.start ?? suggestion
        if Calendar.current.isDate(suggestion, inSameDayAs: startOfYear) {
            return String(localized: "Desde el 1 de enero, para tener \(String(Calendar.current.component(.year, from: suggestion))) completo.")
        }
        return String(localized: "Desde el \(suggestion.dayMonth): lo anterior ya está en tus libros.")
    }
}

// MARK: - «Elige las cuentas» al conectar (canvas `Cuentas`)

struct BankAccountsChoiceView: View {
    let connection: BankConnection
    /// Solo las cuentas nuevas de un banco ya conectado («Elige las cuentas nuevas», canvas `CuentasNuevas`).
    var only: Set<UUID>? = nil
    let onSaved: () -> Void
    @Environment(\.modelContext) private var modelContext
    @State private var model: BankFeedChoices

    init(connection: BankConnection, only: Set<UUID>? = nil, onSaved: @escaping () -> Void) {
        self.connection = connection
        self.only = only
        self.onSaved = onSaved
        _model = State(initialValue: BankFeedChoices(connection: connection, autosave: false, only: only))
    }

    private var isNewOnly: Bool { only != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                #if os(macOS)
                // Mac (canvas `MacHoja`, cuentas): el logo a la izquierda del título.
                HStack(alignment: .top, spacing: 14) {
                    BankLogo(connection: connection, size: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(isNewOnly ? String(localized: "Elige las cuentas nuevas") : String(localized: "Elige las cuentas"))
                            .font(.title3.bold()).foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text(verbatim: lead).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 4)
                #else
                VStack(alignment: .leading, spacing: 6) {
                    BankLogo(connection: connection, size: 48).padding(.bottom, 6)
                    Text(isNewOnly ? String(localized: "Elige las cuentas nuevas") : String(localized: "Elige las cuentas"))
                        .font(.title.bold()).foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: lead).font(.subheadline).foregroundStyle(Palette.ink2)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 4)
                #endif

                #if os(macOS)
                BankFeedTable(model: model).padding(.horizontal, 20)
                #else
                BankFeedCards(model: model).padding(.horizontal, Metrics.gutter)

                Text("Solo lectura. Todo esto se puede cambiar después en «Bancos conectados».")
                    .font(.footnote).foregroundStyle(Palette.ink2)
                    .padding(.horizontal, 32)
                #endif
            }
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            #if os(macOS)
            BankSheetFooter(note: summary + " " + String(localized: "Todo se puede cambiar después en «Bancos conectados»."),
                            title: String(localized: "Listo"), action: save)
            #else
            BankSheetFooter(note: summary, title: String(localized: "Listo"), action: save)
            #endif
        }
        .failureAlert($model.errorMessage)
        .onAppear { model.load(books: Bookkeeper(context: modelContext), isNew: true) }
        #if DEBUG
        // `-qa.bancoListo N`: pulsa «Listo» solo a los N segundos (capturas del camino completo).
        .task {
            let seconds = UserDefaults.standard.integer(forKey: "qa.bancoListo")
            guard seconds > 0 else { return }
            try? await Task.sleep(for: .seconds(seconds))
            save()
        }
        #endif
    }

    private var lead: String {
        let bank = connection.institutionName, count = model.feeds.count
        if isNewOnly {
            return count == 1
                ? String(localized: "\(bank) compartió 1 cuenta nueva. Di adónde va en tus libros y desde cuándo traer sus movimientos. Las que ya traes no cambian.")
                : String(localized: "\(bank) compartió \(count) cuentas nuevas. Di adónde va cada una en tus libros y desde cuándo traer sus movimientos. Las que ya traes no cambian.")
        }
        return count == 1
            ? String(localized: "\(bank) compartió 1 cuenta. Di adónde va en tus libros y desde cuándo traer sus movimientos.")
            : String(localized: "\(bank) compartió \(count) cuentas. Di adónde va cada una en tus libros y desde cuándo traer sus movimientos.")
    }

    private var summary: String {
        let brought = model.broughtCount
        if isNewOnly {
            if brought == 0 {
                return model.feeds.count == 1 ? String(localized: "No traes la cuenta nueva. Puedes traerla después.")
                    : String(localized: "No traes las cuentas nuevas. Puedes traerlas después.")
            }
            return brought == 1 ? String(localized: "Traes 1 cuenta nueva a tus libros.")
                : String(localized: "Traes \(brought) cuentas nuevas a tus libros.")
        }
        if brought == 0 { return String(localized: "No traes ninguna cuenta: el banco queda conectado, sin movimientos.") }
        return String(localized: "Traes \(brought) de \(model.feeds.count) cuentas a tus libros.")
    }

    private func save() {
        if model.saveAll(books: Bookkeeper(context: modelContext)) { onSaved() }
    }
}

#if os(macOS)
// MARK: - Mac: la tabla de «Elige las cuentas» (canvas `MacHoja`, cuentas)

/// Una fila por cuenta del banco: su nombre y tipo, el saldo, «Va a, en tus libros» (menú) y «Traer desde» (calendario),
/// y debajo, en pequeño, por qué se sugiere y desde cuándo.
struct BankFeedTable: View {
    @Bindable var model: BankFeedChoices
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @CompanyQuery(sort: \BankFeed.createdAt) private var allFeeds: [BankFeed]
    @State private var editingDate: UUID?
    @State private var pickedDate = Date.now

    private var books: Bookkeeper { Bookkeeper(context: modelContext) }
    private var wording: BankFeedWording {
        BankFeedWording(model: model, accounts: accounts, allFeeds: allFeeds, books: books)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Cuenta del banco").frame(maxWidth: .infinity, alignment: .leading)
                Text("Saldo").frame(width: 90, alignment: .trailing)
                Text("Va a, en tus libros").frame(width: 200, alignment: .leading)
                Text("Traer desde").frame(width: 124, alignment: .leading)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Palette.ink2)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.separator).frame(height: 0.5) }
            .accessibilityHidden(true)

            ForEach(Array(model.feeds.enumerated()), id: \.element.id) { index, feed in
                row(feed)
                    .background(Color(nsColor: NSColor.alternatingContentBackgroundColors[index % 2 == 0 ? 0 : 1]))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.separator, lineWidth: 0.5) }
    }

    private func row(_ feed: BankFeed) -> some View {
        let choice = model.choices[feed.id] ?? .skip
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: feed.displayName).fontWeight(.semibold).foregroundStyle(Palette.ink)
                    Text(verbatim: wording.kind(of: feed)).font(.caption).foregroundStyle(Palette.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(choice == .skip ? 0.55 : 1)
                .accessibilityElement(children: .combine)
                // En la tarjeta, lo que se debe en positivo, como lo dice el banco.
                Text(verbatim: feed.currentBalance.map { Money(minorUnits: $0).formatted() } ?? "—")
                    .monospacedDigit().foregroundStyle(Palette.ink)
                    .frame(width: 90, alignment: .trailing)
                    .opacity(choice == .skip ? 0.55 : 1)
                    .accessibilityLabel(Text("Saldo"))
                    .accessibilityValue(Text(verbatim: feed.currentBalance.map { Money(minorUnits: $0).formatted() } ?? "—"))
                Picker(selection: Binding(get: { choice }, set: { model.pick($0, for: feed, books: books) })) {
                    ForEach(wording.candidates(for: feed)) { account in
                        Text(verbatim: account.maskedName).tag(BankFeedChoices.Choice.account(account.id))
                    }
                    Divider()
                    Text("Crear cuenta nueva").tag(BankFeedChoices.Choice.new)
                    Text("No traer").tag(BankFeedChoices.Choice.skip)
                } label: {
                    Text("Va a, en tus libros")
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 200)
                Group {
                    if choice != .skip { dateButton(feed) }
                }
                .frame(width: 124, alignment: .leading)
            }
            Text(verbatim: wording.line(feed, choice: choice))
                .font(.caption).foregroundStyle(Palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    /// «Traer desde»: la fecha, que abre un calendario con «Listo».
    private func dateButton(_ feed: BankFeed) -> some View {
        let date = (model.dates[feed.id] ?? feed.importFrom).formatted(.appDateTime.day().month(.abbreviated).year())
        return Button {
            pickedDate = model.dates[feed.id] ?? feed.importFrom
            editingDate = feed.id
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: date).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(Palette.ink2)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(Text("Traer desde"))
        .accessibilityValue(Text(verbatim: date))
        .popover(isPresented: Binding(get: { editingDate == feed.id }, set: { if !$0 { editingDate = nil } })) {
            VStack(alignment: .trailing, spacing: 10) {
                DatePicker("Traer desde", selection: $pickedDate, in: ...Date.now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                Button("Listo") {
                    editingDate = nil
                    model.setDate(pickedDate, for: feed, books: books)
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
    }
}
#endif
