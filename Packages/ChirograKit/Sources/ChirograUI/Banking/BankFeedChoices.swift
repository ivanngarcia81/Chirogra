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
                dates[feed.id] = (try? books.suggestedImportStart(for: suggestion)) ?? feed.importFrom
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
        if choice != .skip { dates[feed.id] = (try? books.suggestedImportStart(for: account)) ?? feed.importFrom }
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

    private func card(_ feed: BankFeed) -> some View {
        let choice = model.choices[feed.id] ?? .skip
        let isOpen = model.open == feed.id
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                IconTile(systemImage: feed.isCreditCard ? "creditcard" : "building.columns", foreground: Palette.surface2,
                         symbol: Palette.ink)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: feed.displayName).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                    Text(verbatim: balanceOnRight ? kind(of: feed) : detail(of: feed)).font(.footnote).foregroundStyle(Palette.ink2)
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
                        Text(verbatim: choice == .skip ? String(localized: "No se trae") : label(of: choice))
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
                        Text(verbatim: label(of: choice)).foregroundStyle(choice == .skip ? Palette.ink2 : Palette.brand)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.medium)).foregroundStyle(Palette.ink2)
                    }
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(Text(verbatim: label(of: choice)))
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
                        Text(verbatim: why(feed, choice: choice))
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
        let options = candidates(for: feed).map { BankFeedChoices.Choice.account($0.id) } + [.new, .skip]
        return VStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element) { index, option in
                Button {
                    withAnimation(.snappy) { model.pick(option, for: feed, books: books) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(Palette.brand)
                            .opacity(option == selected ? 1 : 0).frame(width: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: label(of: option)).foregroundStyle(Palette.ink)
                            if let hint = hint(for: feed, option: option) {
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

    // MARK: Datos

    /// Cuentas de los libros del mismo tipo (banco o tarjeta) que no reciben ya los movimientos de otra cuenta del banco.
    private func candidates(for feed: BankFeed) -> [Account] {
        let subtype: AccountSubtype = feed.isCreditCard ? .creditCard : .bank
        let here = Set(model.feeds.map(\.id))
        let takenElsewhere = Set(allFeeds.filter { !here.contains($0.id) }.compactMap(\.accountID))
        let takenHere = Set(model.feeds.filter { $0.id != feed.id }.compactMap { other -> UUID? in
            if case .account(let id) = model.choices[other.id] { return id }
            return nil
        })
        return accounts.filter { $0.subtype == subtype && !$0.isArchived && !takenElsewhere.contains($0.id) && !takenHere.contains($0.id) }
    }

    private func label(of choice: BankFeedChoices.Choice) -> String {
        switch choice {
        case .skip: String(localized: "No traer")
        case .new: String(localized: "Crear cuenta nueva")
        case .account(let id): accounts.first { $0.id == id }?.maskedName ?? String(localized: "Cuenta")
        }
    }

    private func hint(for feed: BankFeed, option: BankFeedChoices.Choice) -> String? {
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
    private func kind(of feed: BankFeed) -> String {
        switch (feed.plaidType, feed.plaidSubtype) {
        case ("credit", _): String(localized: "Tarjeta de crédito")
        case (_, "savings"), (_, "money market"), (_, "cd"): String(localized: "Ahorro")
        case (_, "checking"): String(localized: "Cheques")
        default: String(localized: "Cuenta")
        }
    }

    /// «Cheques · saldo $12,480.22»; en la tarjeta, lo que se debe: «Tarjeta de crédito · debes $1,284.10».
    private func detail(of feed: BankFeed) -> String {
        guard let amount = feed.currentBalance else { return kind(of: feed) }
        let balance = Money(minorUnits: amount).formatted()
        return feed.isCreditCard ? String(localized: "\(kind(of: feed)) · debes \(balance)")
            : String(localized: "\(kind(of: feed)) · saldo \(balance)")
    }

    /// La sugerencia de «Traer desde», explicada.
    private func why(_ feed: BankFeed, choice: BankFeedChoices.Choice) -> String {
        let account: Account? = if case .account(let id) = choice { accounts.first { $0.id == id } } else { nil }
        let suggestion = (try? books.suggestedImportStart(for: account)) ?? feed.importFrom
        let startOfYear = Calendar.current.dateInterval(of: .year, for: .now)?.start ?? suggestion
        if Calendar.current.isDate(suggestion, inSameDayAs: startOfYear) {
            return String(localized: "Sugerido: desde el 1 de enero, para tener \(String(Calendar.current.component(.year, from: suggestion))) completo.")
        }
        return String(localized: "Sugerido: desde el \(suggestion.dayMonth). Lo anterior ya lo importaste de un archivo.")
    }

    private func nameBinding(_ feed: BankFeed) -> Binding<String> {
        Binding(get: { model.names[feed.id] ?? (feed.name.isEmpty ? feed.officialName : feed.name) },
                set: { model.names[feed.id] = $0 })
    }

    private func dateBinding(_ feed: BankFeed) -> Binding<Date> {
        Binding(get: { model.dates[feed.id] ?? feed.importFrom }, set: { model.setDate($0, for: feed, books: books) })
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

                BankFeedCards(model: model).padding(.horizontal, Metrics.gutter)

                Text("Solo lectura. Todo esto se puede cambiar después en «Bancos conectados».")
                    .font(.footnote).foregroundStyle(Palette.ink2)
                    .padding(.horizontal, 32)
            }
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BankSheetFooter(note: summary, title: String(localized: "Listo"), action: save)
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
