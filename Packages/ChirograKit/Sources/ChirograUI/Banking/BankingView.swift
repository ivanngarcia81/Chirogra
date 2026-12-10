import ChirograCore
import ChirograData
import SwiftData
import SwiftUI

/// Banca del iPhone (canvas `Banca`): las cuentas de dinero con su saldo en libros y lo que les falta («N por
/// revisar», «Conciliada al…»); cada una abre su libro mayor. Debajo, Conciliar, Reglas, los movimientos ya revisados e
/// «Importar extracto», y la bandeja «Por revisar» (banca 1.2; desde la 1.5, los 4 más recientes y «Ver los N»).
struct BankingView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var isAX: Bool { dynamicTypeSize.isAccessibilitySize }
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @CompanyQuery(filter: BankTransaction.visible(#Predicate { $0.statusRaw == "toReview" }),
                  sort: [SortDescriptor(\BankTransaction.date, order: .reverse), SortDescriptor(\BankTransaction.importedAt)])
    private var pending: [BankTransaction]
    @CompanyQuery(sort: \Reconciliation.statementDate, order: .reverse) private var reconciliations: [Reconciliation]
    @CompanyQuery(filter: #Predicate<BankRule> { $0.isActive }) private var rules: [BankRule]
    @CompanyQuery private var invoices: [Invoice]
    @CompanyQuery private var bills: [Bill]
    // 1.5: los bancos conectados (canvas «Chirogra — 1.5», `Main`).
    @CompanyQuery(sort: \BankConnection.connectedAt) private var allConnections: [BankConnection]
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @State private var sync = BankFeedSync.shared
    @State private var connecting = false
    @State private var reconnecting: BankConnection?
    @State private var showsPlans = false
    @State private var managesBanks = false
    /// «×» de la invitación a conectar: no vuelve a salir en este aparato.
    @AppStorage("banca.invitacionBanco.oculta") private var inviteHidden = false
    @State private var importing: BankImportRequest?
    @State private var reviewing: BankTransaction?
    @State private var errorMessage: String?
    @State private var qaReconcile: Account?
    @State private var qaLedger: Account?
    @State private var qaInbox = false
    @State private var qaRules = false

    var body: some View {
        // Solo las líneas de las cuentas de dinero, no todo el diario (revisión del 9-dic).
        let ledger = MoneyBalances(accounts: accounts, books: Bookkeeper(context: modelContext))
        let shown = ledger.moneyAccounts.filter { $0.subtype == .bank || $0.subtype == .creditCard || ledger.balance(of: $0) != 0 }
        let context = BankInboxContext(books: Bookkeeper(context: modelContext), accounts: accounts, invoices: invoices, bills: bills)
        // En la fila del iPhone, la cuenta corta («••4821»): el nombre completo no cabía junto a la propuesta.
        let names = Dictionary(accounts.map { ($0.id, $0.last4.isEmpty ? $0.name : "••\($0.last4)") }, uniquingKeysWith: { first, _ in first })
        let connections = allConnections.filter { $0.status != .disconnected }
        let banner = BankBanner.current(connections, disconnected: allConnections.filter { $0.status == .disconnected }, sync: sync)
        List {
            if let banner {
                Section {
                    BankBannerCard(banner: banner, reconnect: { reconnecting = $0 }, showPlans: { showsPlans = true },
                                   retry: { Task { await sync.syncAll(context: modelContext) } })
                        .listRowInsets(EdgeInsets())
                }
            } else if connections.isEmpty, !shown.isEmpty, !inviteHidden {
                Section {
                    BankInviteCard(connect: { connecting = true }, dismiss: { withAnimation { inviteHidden = true } })
                        .listRowInsets(EdgeInsets())
                }
            }
            if shown.isEmpty {
                Section {
                    BankEmptyCard(connect: { connecting = true }, importFile: { importing = BankImportRequest(file: nil) })
                } footer: {
                    Text("Solo lectura: Chirogra ve tus movimientos y tu saldo, no mueve dinero. Conectar el banco es parte de Chirogra + Bank; importar archivos va con cualquier plan.")
                }
            }
            if !shown.isEmpty { Section {
                ForEach(shown) { account in
                    NavigationLink { LedgerView(account: account) } label: {
                        accountRow(account, balance: ledger.cashBalance(of: account), connections: connections)
                    }
                    .recorridoObjetivo(account.id == shown.first?.id ? "banking.account" : "banking.row")
                }
            } header: {
                HStack(spacing: 0) {
                    SectionLabel(text: String(localized: "Cuentas · saldo en libros"))
                    TermHelp(.bookBalance)
                }
            } footer: {
                Text("Cuánto dinero tiene cada cuenta según lo que registras. Toca una para ver sus movimientos.")
            } }

            if !shown.isEmpty { Section {
                NavigationLink { ReconciliationHubView() } label: {
                    shortcut("Conciliar", systemImage: "checklist", color: Palette.teal, value: nil)
                }
                .recorridoObjetivo("banking.reconcile").id("banking.reconcile")
                NavigationLink { BankRulesView() } label: {
                    shortcut("Reglas", systemImage: "bolt", color: Palette.purple, value: String(localized: "\(rules.count) activas"))
                }
                .recorridoObjetivo("banking.rules").id("banking.rules")
                if !connections.isEmpty {
                    NavigationLink { StablePage { ConnectedBanksView() }.equatable() } label: { connectedBanksShortcut(connections) }
                }
                NavigationLink { BankInboxScreen(initialFilter: .reviewed) } label: {
                    shortcut("Movimientos revisados", systemImage: "tray.full", color: Palette.gray, value: nil)
                }
            } }

            // «Por revisar» al final, siempre (decisión del usuario, 5-dic, con el canvas de la 1.5: con un banco conectado
            // llegan muchos y tapaban las cuentas y su estado; antes, desde el 8-nov, iba arriba si había pendientes).
            if !shown.isEmpty { inboxSection(context: context, names: names) }
        }
        .groupedList()
        #if DEBUG
        .modifier(QABankingScrollsToInbox())
        #endif
        .recorridoDesplazable()
        .screenBackground()
        .navigationTitle("Banca")
        .navigationSubtitle(String(localized: "\(shown.count) cuentas · \(Date.now.monthYear)"))
        .headerTitle()
        .refreshable { await sync.syncAll(context: modelContext) }
        .task { await sync.syncAll(context: modelContext, automatic: true) }
        .toolbar {
            // «Conectar banco» junto a importar, en la misma cápsula (canvas `Main`); con un banco ya conectado, solo el
            // eslabón («Conectar otro banco»).
            ToolbarItemGroup(placement: .primaryAction) {
                Button { connecting = true } label: {
                    if connections.isEmpty {
                        // Con el texto (canvas): un `Label` en la barra sale solo con el icono.
                        HStack(spacing: 7) {
                            Image(systemName: "link")
                            Text("Conectar banco").fontWeight(.semibold)
                        }
                    } else {
                        Label("Conectar otro banco", systemImage: "link").labelStyle(.iconOnly)
                    }
                }
                .headerButton()
                Button { importing = BankImportRequest(file: nil) } label: { Image(systemName: "square.and.arrow.down") }
                    .accessibilityLabel("Importar CSV u OFX")
                    .headerButton()
            }
        }
        .sheet(isPresented: $connecting) { BankConnectFlow(reconnect: nil, onManageBanks: { managesBanks = true }) }
        .sheet(item: $reconnecting) { BankConnectFlow(reconnect: $0) }
        .sheet(isPresented: $showsPlans) {
            BankPlansSheet(origin: .connect) { showsPlans = false }
        }
        .stableDestination(isPresented: $managesBanks) { ConnectedBanksView() }
        .sheet(item: $importing) { request in NavigationStack { BankImportView(initialFile: request.file) }.editorSheetSizing() }
        .sheet(item: $reviewing) { BankReviewSheet(start: $0).editorSheetSizing() }
        .navigationDestination(item: $qaReconcile) { ReconciliationView(account: $0) }
        .navigationDestination(item: $qaLedger) { LedgerView(account: $0) }
        .stableDestination(isPresented: $qaInbox) { BankInboxScreen() }
        // Panel de clientes: «Banco» (bandeja) y «Conciliación» de una cuenta.
        .onClientRoute({ route in
            if route == .bankInbox || route == .connectedBanks { return true }
            if case .reconcile = route { return true }
            return false
        }) { route in
            if case .reconcile(let id) = route {
                qaReconcile = accounts.first { $0.id == id && ($0.subtype == .bank || $0.subtype == .creditCard) }
            } else if route == .connectedBanks {
                managesBanks = true
            } else {
                qaInbox = true
            }
        }
        .stableDestination(isPresented: $qaRules) { BankRulesView() }
        .failureAlert($errorMessage)
        #if DEBUG
        .task {
            try? await Task.sleep(for: .seconds(1))
            sync.applyQA(connections: allConnections, books: Bookkeeper(context: modelContext))
            if let file = QABanking.importFile { importing = BankImportRequest(file: file); return }
            if let index = QABanking.reviewIndex, pending.indices.contains(index) { reviewing = pending[index] }
            let bankAccounts = shown.filter { $0.subtype == .bank || $0.subtype == .creditCard }
            if let index = QABanking.reconcileIndex, bankAccounts.indices.contains(index) { qaReconcile = bankAccounts[index] }
            if QABanking.opensInbox { qaInbox = true }
            if QABanking.opensRules { qaRules = true }
            if QABankConnect.opensFlow { connecting = true }
            if UserDefaults.standard.bool(forKey: "qa.bancoBancos") { managesBanks = true }
            // `-qa.bancoFicha 1`: la ficha de la primera cuenta con banco conectado; `-qa.bancoFicha tarjeta`, la de la tarjeta.
            if let ficha = UserDefaults.standard.string(forKey: "qa.bancoFicha"),
               let id = feeds.first(where: { $0.accountID != nil && (ficha != "tarjeta" || $0.isCreditCard) })?.accountID {
                qaLedger = accounts.first { $0.id == id }
            }
            if UserDefaults.standard.bool(forKey: "qa.aceptarSugeridas") {
                let context = BankInboxContext(books: Bookkeeper(context: modelContext), accounts: accounts, invoices: invoices, bills: bills)
                _ = BankReview.acceptAll(pending, context: context)
            }
        }
        #endif
    }

    private func inboxSection(context: BankInboxContext, names: [UUID: String]) -> some View {
        BankInboxSection(transactions: pending, context: context, accountNames: names,
                         review: { reviewing = $0 }, importStatement: { importing = BankImportRequest(file: nil) },
                         report: { errorMessage = $0 })
    }

    /// Fila de una cuenta (canvas `Banca`; 1.5, canvas `Main`): con banco conectado, su logo y «● Al día · hace 5 min»
    /// con el banco a la derecha; importada de archivos, «● Por archivo · hasta el 14 nov»; si no, «N por revisar»,
    /// «Conciliada al…» o el código. El saldo en libros a la derecha.
    private func accountRow(_ account: Account, balance: Int64, connections: [BankConnection]) -> some View {
        // La cuenta del banco con la conexión viva (tras reconectar, la cuenta tiene también la del banco viejo).
        let feed = BankFeedRules.feed(for: account.id, feeds: feeds, connections: allConnections)
        let connection = feed.flatMap { feed in connections.first { $0.id == feed.connectionID } }
        // 1.5 (canvas `BancaDesconectados`): desconectado por pasar 30 días sin plan con banco.
        let gone = connection == nil ? feed
            .flatMap { feed in allConnections.first { $0.id == feed.connectionID && sync.isPlanDisconnected($0) } } : nil
        let lastImport = connection == nil ? lastImportedDate(of: account) : nil
        let count = pending.filter { $0.accountID == account.id }.count
        let status = ReconciliationText.status(of: account, reconciliations: reconciliations)
        let subtitle: (String, Color) = count > 0 ? (String(localized: "\(count) por revisar"), Palette.warning)
            : reconciliations.contains(where: { $0.accountID == account.id }) ? (status.text, status.color)
            : (String(localized: "Saldo en libros · \(account.code)"), Palette.ink2)
        return HStack(spacing: 12) {
            if let connection {
                BankLogo(connection: connection, size: Metrics.iconTile)
            } else if lastImport != nil || gone != nil {
                IconTile(systemImage: "doc", foreground: Palette.gray)
            } else {
                IconTile(systemImage: account.bankSymbol, foreground: account.bankColor)
            }
            VStack(alignment: .leading, spacing: 1) {
                // Hasta dos líneas: en el iPhone «Cuenta corriente ••4821» se cortaba en «••4…» (3-nov).
                // 1.5 (canvas `Main`): el saldo en la línea del nombre y el estado debajo, a todo el ancho (con el saldo al
                // lado, «● Por archivo · hasta el 14 nov» no cabía).
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(account.maskedName).foregroundStyle(Palette.ink).lineLimit(isAX ? nil : 2)
                    if !isAX {
                        Spacer(minLength: 8)
                        Text(balance.money).monospacedDigit().foregroundStyle(Palette.ink).fixedSize()
                    }
                }
                if let connection {
                    BankStateLine(state: sync.liveState(of: connection), bankName: isAX ? nil : connection.institutionName)
                } else if let gone {
                    HStack(spacing: 5) {
                        StatusDot(color: Palette.gray)
                        Text(sync.planDisconnectionDate(of: gone).map { String(localized: "Desconectada · el \($0.dayMonth)") }
                             ?? String(localized: "Desconectada"))
                    }
                    .font(.footnote).foregroundStyle(Palette.ink2).lineLimit(1)
                    .accessibilityElement(children: .combine)
                } else if let lastImport {
                    HStack(spacing: 5) {
                        StatusDot(color: Palette.gray)
                        Text("Por archivo · hasta el \(lastImport.dayMonth)")
                    }
                    .font(.footnote).foregroundStyle(Palette.ink2).lineLimit(1)
                    .accessibilityElement(children: .combine)
                } else {
                    Text(subtitle.0).font(.footnote).foregroundStyle(subtitle.1).lineLimit(isAX ? nil : 1)
                }
                // Con letra de accesibilidad, el saldo debajo: en fila dejaba el nombre en «Cu e…» (QA del 10-nov).
                if isAX { Text(balance.money).monospacedDigit().foregroundStyle(Palette.ink) }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// El día del último movimiento importado de un archivo (CSV u OFX) en esta cuenta.
    private func lastImportedDate(of account: Account) -> Date? {
        let plaid = BankSourceKind.plaid.rawValue
        let accountID: UUID? = account.id
        var descriptor = FetchDescriptor<BankTransaction>(predicate: #Predicate { $0.accountID == accountID && $0.sourceRaw != plaid },
                                                          sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 1
        return (try? modelContext.fetch(descriptor))?.first?.date
    }

    /// «Bancos conectados  ● 2 · Al día» (o «● 1 pide entrar», «En pausa»…).
    private func connectedBanksShortcut(_ connections: [BankConnection]) -> some View {
        HStack(spacing: 12) {
            IconTile(systemImage: "link", foreground: Palette.brandFill)
            // El título en una línea: en inglés, «Connected Banks» con «● 2 · Up to date» no cabe en el iPhone y se
            // partía en dos; entonces el estado se queda en su forma corta («● 2»: el punto ya dice cómo está).
            Text("Bancos conectados").foregroundStyle(Palette.ink).layoutPriority(1)
            Spacer(minLength: 8)
            if let summary = BankConnectionsSummary(connections: connections, sync: sync) {
                ViewThatFits(in: .horizontal) {
                    ForEach(summary.forms, id: \.self) { form in
                        HStack(spacing: 5) {
                            StatusDot(color: summary.color)
                            Text(verbatim: form).foregroundStyle(Palette.ink2).lineLimit(1)
                        }
                    }
                }
            }
        }
        .frame(minHeight: Metrics.target)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func shortcut(_ title: LocalizedStringKey, systemImage: String, color: Color, value: String?) -> some View {
        HStack(spacing: 12) {
            IconTile(systemImage: systemImage, foreground: color)
            Text(title).foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            if let value { Text(verbatim: value).foregroundStyle(Palette.ink2) }
        }
        .frame(minHeight: Metrics.target)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension Account {
    /// Icono de una cuenta de dinero (canvas: banco en azul, ahorro en verde, tarjeta en índigo, efectivo en verde).
    var bankSymbol: String {
        switch subtype {
        case .creditCard: "creditcard"
        case .cash: "banknote"
        default: "building.columns"
        }
    }

    var bankColor: Color {
        switch subtype {
        case .creditCard: Palette.creditCard
        case .cash: Palette.green
        default:
            ["ahorro", "saving"].contains { name.lowercased().contains($0) } ? Palette.green : Palette.bankAccount
        }
    }
}

/// Movimientos del mes de una cuenta de dinero (canvas `BancaCuentas`, Mac, y `iPadBancaCuentas`): la cuenta con su
/// saldo en grande y la tabla del mes (saldo inicial, retiro, depósito y saldo acumulado), con el mes anterior y el
/// siguiente. Es el detalle de la cuenta elegida en Banca cuando la columna es ancha.
struct AccountMovementsView: View {
    let account: Account
    @State private var monthOffset = 0
    @Environment(\.modelContext) private var modelContext
    @ScaledMetric(relativeTo: .subheadline) private var amountWidth: CGFloat = 104
    @ScaledMetric(relativeTo: .subheadline) private var dateWidth: CGFloat = 58

    /// Movimientos del mes: el saldo sigue lo que ve el usuario (una tarjeta de crédito en negativo, lo que se debe).
    var body: some View {
        let month = DateInterval.month(containing: .now, offset: monthOffset)
        let end = month.end.addingTimeInterval(-1)
        let ledger = LedgerView.ledger(for: account, from: month.start, to: end)
        let sign: Int64 = account.subtype == .creditCard ? -1 : 1
        let lines = Dictionary((account.lines ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // Las líneas de la cuenta, no todo el diario (revisión del 9-dic); como `Ledger.cashBalance(of:)`.
        let posted = Bookkeeper(context: modelContext).postedBalance(of: account)
        let balance = account.subtype == .creditCard ? -posted : posted
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(account.maskedName).font(.subheadline).foregroundStyle(Palette.ink2)
                Text(balance.money).font(.amount(40)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.6)
                Text("Saldo en libros · \(account.code)").font(.subheadline).foregroundStyle(Palette.ink2)
            }
            .accessibilityElement(children: .combine)

            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack { header; Spacer(minLength: 8); monthStepper(month) }
                    VStack(alignment: .leading, spacing: 4) { header; monthStepper(month) }
                }
                TableCard {
                    Text("Fecha").frame(width: dateWidth, alignment: .leading)
                    Text("Descripción").frame(minWidth: 100, maxWidth: .infinity, alignment: .leading)
                    Text("Categoría o cuenta").frame(minWidth: 90, maxWidth: 190, alignment: .leading)
                    Text("Retiro").amountColumn(amountWidth)
                    Text("Depósito").amountColumn(amountWidth)
                    Text("Saldo").amountColumn(amountWidth)
                } rows: {
                    TableRow {
                        Text(month.start.dayMonth).foregroundStyle(Palette.ink2).frame(width: dateWidth, alignment: .leading)
                        Text("Saldo inicial").frame(minWidth: 100, maxWidth: .infinity, alignment: .leading)
                        Color.clear.frame(minWidth: 90, maxWidth: 190, maxHeight: 1)
                        Color.clear.frame(width: amountWidth, height: 1)
                        Color.clear.frame(width: amountWidth, height: 1)
                        Text((sign * ledger.openingBalance).money).amountColumn(amountWidth)
                    }
                    .fontWeight(.semibold)
                    ForEach(Array(ledger.rows.enumerated()), id: \.element.id) { index, row in
                        TableRow {
                            Text(row.movement.date.dayMonth).foregroundStyle(Palette.ink2).frame(width: dateWidth, alignment: .leading)
                            Text(row.movement.memo.isEmpty ? String(localized: "Asiento") : row.movement.memo)
                                .lineLimit(1).frame(minWidth: 100, maxWidth: .infinity, alignment: .leading)
                            Text(counterpart(of: lines[row.movement.id])).foregroundStyle(Palette.ink2).lineLimit(1)
                                .frame(minWidth: 90, maxWidth: 190, alignment: .leading)
                            Text(row.movement.credit > 0 ? row.movement.credit.money : "").amountColumn(amountWidth)
                            Text(row.movement.debit > 0 ? row.movement.debit.money : "").foregroundStyle(Palette.positive)
                                .amountColumn(amountWidth)
                            Text((sign * row.balance).money).amountColumn(amountWidth)
                        }
                        .zebra(index + 1)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(LedgerView.spokenMovement(row))
                    }
                    if ledger.rows.isEmpty {
                        Text("Sin movimientos este mes").font(.subheadline).foregroundStyle(Palette.ink2)
                            .frame(maxWidth: .infinity).padding(.vertical, 32)
                    }
                }
                Text("\(String(localized: "\(ledger.rows.count) movimientos")) · \(String(localized: "Saldo al \(end.dayMonth) \((sign * ledger.closingBalance).money)"))")
                    .font(.footnote).foregroundStyle(Palette.ink2)
                    .padding(.horizontal, 2)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("Movimientos").font(.cardTitle).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
            NavigationLink("Libro mayor") { LedgerView(account: account) }.font(.subheadline).tint(Palette.brand)
        }
    }

    private func monthStepper(_ month: DateInterval) -> some View {
        HStack(spacing: 4) {
            Button { monthOffset -= 1 } label: { Image(systemName: "chevron.left").frame(width: Metrics.target, height: Metrics.target) }
                .accessibilityLabel("Mes anterior")
            Text(month.start.monthYear)
                .font(.subheadline).foregroundStyle(Palette.ink2).monospacedDigit()
            Button { monthOffset += 1 } label: { Image(systemName: "chevron.right").frame(width: Metrics.target, height: Metrics.target) }
                .disabled(monthOffset >= 0)
                .accessibilityLabel("Mes siguiente")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.brand)
    }

    /// La otra cuenta del asiento («Varias» si hay más de una).
    private func counterpart(of line: JournalLine?) -> String {
        guard let line, let entry = line.entry else { return "—" }
        let others = Set((entry.lines ?? []).compactMap(\.account).filter { $0.id != line.account?.id }.map(\.maskedName))
        return others.count == 1 ? others.first! : others.isEmpty ? "—" : String(localized: "Varias")
    }
}
