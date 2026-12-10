#if os(macOS)
import ChirograCore
import ChirograData
import SwiftData
import SwiftUI

/// Mac: Banca como tabla + inspector (canvas `BancaCuentas`). Arriba, las cuentas de dinero como tarjetas que se eligen
/// (icono de color, saldo en libros de 24 y código); debajo, los movimientos del mes de la cuenta elegida en la tabla
/// Fecha · Descripción · Categoría o cuenta · Retiro · Depósito · Saldo, con el mes anterior y el siguiente. El
/// inspector muestra el movimiento elegido (Detalles, Conciliación) con «Abrir asiento» y «Ver en libro mayor».
/// Banca 1.2: «Importar extracto» y «Por revisar N» en la barra (también arrastrando el archivo a la página); la
/// bandeja, las reglas y la conciliación son subsecciones de Banca en la barra lateral.
struct BankingTablePage: View {
    static let isReady = true
    @Binding var selection: UUID?
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    /// Cuenta elegida en las tarjetas; sin elegir, la primera (o la de `-qa.cuenta N` en Debug).
    @State private var accountID: UUID?
    @State private var monthOffset = BankingTablePage.initialMonthOffset
    @State private var query = ""
    @State private var choosingMovement = false
    @State private var adding: NewMovement?
    @State private var openedEntry: JournalEntry?
    @State private var openedLedger: Account?
    @State private var importing: BankImportRequest?
    @Environment(\.openSidebarItem) private var openSidebarItem
    @CompanyQuery(filter: BankTransaction.visible(#Predicate { $0.statusRaw == "toReview" })) private var pending: [BankTransaction]
    @CompanyQuery(filter: BankTransaction.visible(#Predicate { $0.matchedLineID != nil })) private var matchedFromBank: [BankTransaction]
    @CompanyQuery private var reconciliations: [Reconciliation]
    // 1.5: los bancos conectados (canvas «Chirogra — 1.5», `MacBanca`).
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery(sort: \BankConnection.connectedAt) private var allConnections: [BankConnection]
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @State private var sync = BankFeedSync.shared
    @State private var connecting = false
    @State private var reconnecting: BankConnection?
    @State private var showsPlans = false
    @AppStorage("banca.invitacionBanco.oculta") private var inviteHidden = false

    var body: some View {
        // Solo las líneas de las cuentas de dinero, no todo el diario (revisión del 9-dic).
        let ledger = MoneyBalances(accounts: accounts, books: Bookkeeper(context: modelContext))
        let connections = allConnections.filter { $0.status != .disconnected }
        let banner = BankBanner.current(connections, disconnected: allConnections.filter { $0.status == .disconnected }, sync: sync)
        let shown = ledger.moneyAccounts.filter { $0.subtype == .bank || $0.subtype == .creditCard || ledger.balance(of: $0) != 0 }
        let account = shown.first { $0.id == accountID } ?? shown[safe: Self.initialAccountIndex] ?? shown.first
        let month = DateInterval.month(containing: .now, offset: monthOffset)
        let statement = account.map { BankStatement(account: $0, month: month) }
        let rows = statement?.rows ?? []
        let filtered = filter(rows)
        MacTablePage(
            title: String(localized: "Banca"),
            subtitle: String(localized: "\(shown.count) cuentas · \(month.start.monthYear)"),
            rows: filtered, footer: footer(statement, filtered: filtered.count),
            query: $query, searchPrompt: Text("Descripción, cuenta o monto"),
            selection: $selection,
            sortOrder: [KeyPathComparator(\BankMovement.order)],
            addTitle: String(localized: "Nuevo movimiento"), onAdd: { choosingMovement = true },
            onOpen: { openedEntry = $0.entry },
            empty: empty(shown: shown, rows: rows, month: month),
            inspectorTitle: { $0 == nil ? (account?.maskedName ?? String(localized: "Movimiento")) : String(localized: "Movimiento") },
            inspectorPlaceholder: String(localized: "Selecciona un movimiento para ver sus detalles."),
            // 1.5 (canvas `MacBanca`): sin movimiento elegido, la cuenta de la tarjeta elegida.
            emptyInspector: account.map { account in
                AnyView(BankAccountInspector(account: account, cashBalance: ledger.cashBalance(of: account),
                                             connect: { connecting = true },
                                             manageBanks: { openSidebarItem?(.banking(.connected)) }))
            }
        ) {
            TableColumn("Fecha", value: \.order) { movement in
                MacCellText(text: movement.date.dayMonth)
            }
            .width(min: 50, ideal: 58, max: 90)
            TableColumn("Descripción", value: \.memo) { movement in
                Text(movement.memo).lineLimit(1)
            }
            .width(min: 110, ideal: 160)
            TableColumn("Categoría o cuenta", value: \.counterpart) { movement in
                MacCellText(text: movement.counterpart)
            }
            .width(min: 90, ideal: 120, max: 220)
            TableColumn("Retiro", value: \.withdrawal) { movement in
                Text(movement.withdrawal > 0 ? movement.withdrawal.money : "").monospacedDigit()
            }
            .width(min: 70, ideal: 84, max: 130)
            .alignment(.trailing)
            TableColumn("Depósito", value: \.deposit) { movement in
                MacCellText(text: movement.deposit > 0 ? movement.deposit.money : "", color: Palette.positive).monospacedDigit()
            }
            .width(min: 70, ideal: 84, max: 130)
            .alignment(.trailing)
            TableColumn("Saldo", value: \.balance) { movement in
                Text(movement.balance.money).monospacedDigit().fontWeight(.semibold)
            }
            .width(min: 76, ideal: 92, max: 140)
            .alignment(.trailing)
        } filter: {
            if !shown.isEmpty {
                HStack(spacing: 4) {
                    Text("Saldo en libros de cada cuenta").font(.subheadline).foregroundStyle(Palette.ink2)
                    TermHelp(.bookBalance)
                }
                .padding(.horizontal, 2)
                .padding(.bottom, -4)
                if let banner {
                    BankBannerCard(banner: banner, reconnect: { reconnecting = $0 }, showPlans: { showsPlans = true },
                                   retry: { Task { await sync.syncAll(context: modelContext) } })
                        .frame(maxWidth: 620, alignment: .leading)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                } else if connections.isEmpty, !shown.isEmpty, !inviteHidden {
                    BankInviteCard(connect: { connecting = true }, dismiss: { withAnimation { inviteHidden = true } })
                        .frame(maxWidth: 620, alignment: .leading)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                }
                BankAccountCards(accounts: shown, balance: { ledger.cashBalance(of: $0) }, selection: account?.id,
                                 connection: { account in
                                     BankFeedRules.feed(for: account.id, feeds: feeds, connections: connections).flatMap { feed in
                                         connections.first { $0.id == feed.connectionID }.map { ($0, feed) }
                                     }
                                 }) { picked in
                    accountID = picked
                    selection = nil
                }
                if let account {
                    MovementsHeader(account: account, month: month, monthOffset: $monthOffset)
                }
            }
        } inspector: { movement in
            BankMovementInspector(movement: movement, account: account,
                                  status: bankStatus(of: movement))
        } actions: { movement in
            if let entry = movement.entry {
                Button("Abrir asiento") { openedEntry = entry }.buttonStyle(.primary)
            }
            if let account {
                Button("Ver en libro mayor") { openedLedger = account }.buttonStyle(.secondary)
            }
        }
        .task { await sync.syncAll(context: modelContext, automatic: true) }
        .sheet(isPresented: $connecting) { BankConnectFlow(reconnect: nil, onManageBanks: { openSidebarItem?(.banking(.connected)) }) }
        .sheet(item: $reconnecting) { BankConnectFlow(reconnect: $0) }
        .sheet(isPresented: $showsPlans) {
            BankPlansSheet(origin: .connect) { showsPlans = false }
        }
        .toolbar {
            // 1.5: «Conectar banco» junto a importar (canvas `MacBanca`).
            ToolbarItem(placement: .primaryAction) {
                Button { connecting = true } label: {
                    Label(connections.isEmpty ? "Conectar banco" : "Conectar otro banco", systemImage: "link").labelStyle(.titleAndIcon)
                }
                .help("Los movimientos de tu banco llegan solos a «Por revisar» (solo lectura, con Plaid)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { importing = BankImportRequest(file: nil) } label: {
                    Label("Importar extracto", systemImage: "square.and.arrow.down").labelStyle(.titleAndIcon)
                }
                .help("Importa un extracto CSV, OFX o QFX (también puedes arrastrarlo aquí)")
            }
            if !pending.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button { openSidebarItem?(.banking(.inbox)) } label: {
                        Label("Revisar \(pending.count)", systemImage: "tray").labelStyle(.titleAndIcon)
                    }
                    .help("Abre la bandeja «Por revisar»")
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, let file = try? BankImportFile.load(url) else { return false }
            importing = BankImportRequest(file: file)
            return true
        }
        .sheet(item: $importing) { request in
            NavigationStack { BankImportView(initialFile: request.file, preferredAccountID: account?.id) }.editorSheetSizing()
        }
        .onChange(of: monthOffset) { selection = nil }
        .onAppear { showLatestMonthIfEmpty() }
        .onChange(of: accountID) { showLatestMonthIfEmpty() }
        .confirmationDialog("Nuevo movimiento", isPresented: $choosingMovement) {
            Button("Gasto") { adding = .expense }
            ForEach(JournalTemplate.allCases) { template in
                Button(template.title) { adding = .template(template) }
            }
            Button("Asiento a mano") { adding = .entry }
        } message: {
            Text("Los cobros de facturas se registran desde la factura.")
        }
        .sheet(item: $adding) { kind in
            NavigationStack {
                switch kind {
                case .expense: ExpenseEditorView()
                case .entry: JournalEntryEditorView()
                case .template(let template): JournalEntryEditorView(template: template)
                }
            }
            .editorSheetSizing()
        }
        .navigationDestination(item: $openedEntry) { JournalEntryDetailView(entry: $0) }
        .navigationDestination(item: $openedLedger) { LedgerView(account: $0, inDetailColumn: true) }
        #if DEBUG
        // `-qa.nuevo 1` pregunta «Nuevo movimiento»; `-qa.abrir 1` abre el asiento del movimiento elegido con `-qa.fila`.
        .task {
            try? await Task.sleep(for: .seconds(1))
            if UserDefaults.standard.bool(forKey: "qa.nuevo") { choosingMovement = true }
            if QABankConnect.opensFlow { connecting = true }
            if let file = QABanking.importFile { importing = BankImportRequest(file: file) }
            guard UserDefaults.standard.bool(forKey: "qa.abrir"), let id = selection,
                  let line = journalLine(id: id) else { return }
            openedEntry = line.entry
        }
        #endif
    }

    /// Conciliación del movimiento: conciliado en una conciliación terminada o abierta, emparejado con un movimiento
    /// del banco o registrado a mano.
    private func bankStatus(of movement: BankMovement) -> (text: String, color: Color) {
        let line = journalLine(id: movement.id)
        if let id = line?.reconciliationID {
            let done = reconciliations.first { $0.id == id }?.isCompleted ?? false
            return done ? (String(localized: "Conciliado"), Palette.green) : (String(localized: "Marcado en la conciliación abierta"), Palette.orange)
        }
        if matchedFromBank.contains(where: { $0.matchedLineID == movement.id }) {
            return (String(localized: "Emparejado con el banco"), Palette.blue)
        }
        return (String(localized: "Registrado a mano"), Palette.gray)
    }

    private func filter(_ rows: [BankMovement]) -> [BankMovement] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return rows }
        return rows.filter {
            $0.memo.localizedStandardContains(text) || $0.counterpart.localizedStandardContains(text)
                || $0.withdrawal.money.contains(text) || $0.deposit.money.contains(text)
        }
    }

    /// «11 movimientos · Saldo inicial $38,940.62 · Saldo al 31 oct $42,130.18» (canvas: la fila «Saldo inicial» y el pie).
    private func footer(_ statement: BankStatement?, filtered: Int) -> String {
        guard let statement else { return String(localized: "Sin cuentas de banco") }
        let total = statement.rows.count
        let count = filtered == total ? String(localized: "\(total) movimientos")
            : String(localized: "\(filtered) de \(total) movimientos")
        let end = statement.month.end.addingTimeInterval(-1)
        return [count, String(localized: "Saldo inicial \(statement.opening.money)"),
                String(localized: "Saldo al \(end.dayMonth) \(statement.closing.money)")].joined(separator: " · ")
    }

    /// Libros sin ninguna línea en el diario: una sola fila pedida a SQLite (antes, todas las líneas de la empresa).
    private var hasNoJournalLines: Bool {
        var descriptor = FetchDescriptor<JournalLine>(predicate: CompanySession.predicate(nil))
        descriptor.fetchLimit = 1
        return (try? modelContext.fetch(descriptor).isEmpty) ?? false
    }

    private func empty(shown: [Account], rows: [BankMovement], month: DateInterval) -> MacTableEmpty {
        if shown.isEmpty {
            return MacTableEmpty(guide: .banking, action: nil)
        }
        if hasNoJournalLines {
            // Libros nuevos: qué se verá aquí y, para empezar, el dinero que pone el dueño (plantilla de asiento).
            return MacTableEmpty(systemImage: "building.columns", title: String(localized: "Aún no hay movimientos"),
                                 message: String(localized: "Aquí verás cada cobro, gasto y pago de esta cuenta, con su saldo. Si pusiste dinero de tu bolsillo para empezar, regístralo aquí."),
                                 actionTitle: JournalTemplate.ownerContribution.title,
                                 action: { adding = .template(.ownerContribution) }, isGuide: true)
        }
        if rows.isEmpty {
            return MacTableEmpty(systemImage: "calendar", title: String(localized: "Sin movimientos en \(month.start.monthYear)"),
                                 message: String(localized: "Los cobros, gastos y asientos que usan esta cuenta aparecen aquí."),
                                 actionTitle: String(localized: "Mes anterior"), action: { monthOffset -= 1 })
        }
        return MacTableEmpty(title: String(localized: "Sin resultados"),
                             message: String(localized: "Ningún movimiento coincide con la búsqueda."),
                             actionTitle: String(localized: "Quitar búsqueda"), action: { query = "" })
    }

    /// `-qa.cuenta N` elige la cuenta N de las tarjetas y `-qa.mes N` el mes de hace N meses (solo Debug).
    private static var initialAccountIndex: Int {
        #if DEBUG
        UserDefaults.standard.integer(forKey: "qa.cuenta")
        #else
        0
        #endif
    }

    /// Una línea del diario por su id (índice del esquema 9), sin leer todas las de la empresa.
    private func journalLine(id: UUID) -> JournalLine? {
        var descriptor = FetchDescriptor<JournalLine>(predicate: CompanySession.predicate(#Predicate<JournalLine> { $0.id == id }))
        descriptor.fetchLimit = 1
        return (try? modelContext.fetch(descriptor))?.first
    }

    /// La cuenta de las tarjetas que se ve (la misma regla que `body`).
    private var visibleAccount: Account? {
        let ledger = MoneyBalances(accounts: accounts, books: Bookkeeper(context: modelContext))
        let shown = ledger.moneyAccounts.filter { $0.subtype == .bank || $0.subtype == .creditCard || ledger.balance(of: $0) != 0 }
        return shown.first { $0.id == accountID } ?? shown[safe: Self.initialAccountIndex] ?? shown.first
    }

    /// Decisión del usuario (2-nov): si la cuenta no tiene movimientos en el mes que se ve (p. ej. a primeros de mes),
    /// se pasa al último mes en que sí los tiene, en lugar de una tabla vacía. Al abrir y al cambiar de cuenta.
    private func showLatestMonthIfEmpty() {
        #if DEBUG
        if UserDefaults.standard.object(forKey: "qa.mes") != nil { return }
        #endif
        guard let account = visibleAccount else { return }
        let month = DateInterval.month(containing: .now, offset: monthOffset)
        let dates = (account.lines ?? []).compactMap { $0.entry?.date }
        guard !dates.contains(where: { month.contains($0) && $0 < month.end }), let latest = dates.max() else { return }
        let months = Calendar.current.dateComponents([.month], from: DateInterval.month(containing: latest).start,
                                                     to: DateInterval.month(containing: .now).start).month ?? 0
        monthOffset = -max(months, 0)
    }

    private static var initialMonthOffset: Int {
        #if DEBUG
        -abs(UserDefaults.standard.integer(forKey: "qa.mes"))
        #else
        0
        #endif
    }
}

// MARK: - Datos

/// Movimiento de una cuenta de dinero en el mes: una línea de asiento contabilizada, con el saldo acumulado como lo ve
/// el usuario (una tarjeta de crédito en negativo, lo que se debe). Claves de orden `nonisolated` para la tabla.
private nonisolated struct BankMovement: Identifiable {
    /// La línea del asiento.
    let id: UUID
    /// Posición en el mes (orden de fecha); ordena la columna «Fecha».
    let order: Int
    let date: Date
    let memo: String
    /// La otra cuenta del asiento («Varias» si hay más de una).
    let counterpart: String
    let withdrawal: Int64
    let deposit: Int64
    let balance: Int64
    let entry: JournalEntry?
}

/// Movimientos del mes de una cuenta (lo mismo que `AccountMovementsView`): saldo inicial, filas y saldo final.
private struct BankStatement {
    let month: DateInterval
    let opening: Int64
    let closing: Int64
    let rows: [BankMovement]

    init(account: Account, month: DateInterval) {
        let ledger = LedgerView.ledger(for: account, from: month.start, to: month.end.addingTimeInterval(-1))
        let sign: Int64 = account.subtype == .creditCard ? -1 : 1
        let lines = Dictionary((account.lines ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.month = month
        opening = sign * ledger.openingBalance
        closing = sign * ledger.closingBalance
        rows = ledger.rows.enumerated().map { index, row in
            let line = lines[row.movement.id]
            return BankMovement(id: row.movement.id, order: index, date: row.movement.date,
                                memo: row.movement.memo.isEmpty ? String(localized: "Asiento") : row.movement.memo,
                                counterpart: Self.counterpart(of: line),
                                withdrawal: row.movement.credit, deposit: row.movement.debit,
                                balance: sign * row.balance, entry: line?.entry)
        }
    }

    private static func counterpart(of line: JournalLine?) -> String {
        guard let line, let entry = line.entry else { return "—" }
        let others = Set((entry.lines ?? []).compactMap(\.account).filter { $0.id != line.account?.id }.map(\.maskedName))
        return others.count == 1 ? others.first! : others.isEmpty ? "—" : String(localized: "Varias")
    }
}

// MARK: - Piezas

/// Tarjetas de las cuentas (canvas `BancaCuentas`): icono de color de 22, nombre, saldo de 24 y «Saldo en libros ·
/// código»; la elegida con el borde de Tinta. Funcionan como un grupo de opciones (una sola elegida).
private struct BankAccountCards: View {
    let accounts: [Account]
    let balance: (Account) -> Int64
    let selection: UUID?
    /// 1.5: el banco conectado de cada cuenta y su cuenta del banco (el logo, «Saldo en libros · según el banco $X» y
    /// «● Al día · hace 5 min» en la tarjeta, canvas `MacBanca`).
    var connection: (Account) -> (BankConnection, BankFeed)? = { _ in nil }
    let pick: (UUID) -> Void
    @State private var sync = BankFeedSync.shared

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)], spacing: 12) {
            ForEach(accounts) { account in
                card(account, isSelected: account.id == selection)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cuentas")
    }

    private func card(_ account: Account, isSelected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
        let amount = balance(account).money
        return Button { pick(account.id) } label: {
            VStack(alignment: .leading, spacing: 2) {
                let linked = connection(account)
                let bank = linked?.0
                HStack(spacing: 8) {
                    if let bank {
                        BankLogo(connection: bank, size: 22)
                    } else {
                        Image(systemName: account.bankSymbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(account.bankColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    Text(account.maskedName).font(.body.weight(.semibold)).foregroundStyle(Palette.ink).lineLimit(1)
                }
                Text(amount).font(.amount(24)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.top, 4)
                if let bank {
                    if let current = linked?.1.currentBalance {
                        // Lo que se debe en la tarjeta, en negativo como su saldo en libros.
                        let bankCash = account.type == .liability ? -current : current
                        // Entera si cabe; si no, sin «Saldo en libros» (ya lo dice el título de las tarjetas).
                        ViewThatFits(in: .horizontal) {
                            Text("Saldo en libros · según el banco \(bankCash.money)")
                            Text("Según el banco \(bankCash.money)")
                        }
                        .font(.subheadline).foregroundStyle(Palette.ink2).lineLimit(1)
                    }
                    BankStateLine(state: sync.liveState(of: bank), bankName: nil)
                        .padding(.top, 1)
                } else {
                    Text("Saldo en libros · \(account.code)").font(.subheadline).foregroundStyle(Palette.ink2).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 12, trailing: 12))
            .background(Palette.surface, in: shape)
            .overlay(shape.strokeBorder(isSelected ? Palette.brandFill : Palette.separator, lineWidth: isSelected ? 2 : 0.5))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(account.maskedName), \(amount)"))
        .accessibilityHint(String(localized: "Muestra sus movimientos"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// «Movimientos · Corriente ••4821» con el mes y sus flechas (canvas: título de 13 bold y «Octubre 2026» a la derecha).
private struct MovementsHeader: View {
    let account: Account
    let month: DateInterval
    @Binding var monthOffset: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Movimientos · \(account.maskedName)").font(.headline).foregroundStyle(Palette.ink).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                Button { monthOffset -= 1 } label: { Image(systemName: "chevron.left").frame(width: Metrics.target, height: Metrics.target) }
                    .accessibilityLabel("Mes anterior")
                Text(month.start.monthYear).font(.subheadline).foregroundStyle(Palette.ink2).monospacedDigit()
                Button { monthOffset += 1 } label: { Image(systemName: "chevron.right").frame(width: Metrics.target, height: Metrics.target) }
                    .disabled(monthOffset >= 0)
                    .accessibilityLabel("Mes siguiente")
            }
            .buttonStyle(.borderless)
            .tint(Palette.brand)
        }
        .padding(.top, 4)
        .padding(.horizontal, 2)
    }
}

/// Inspector del movimiento (canvas `BancaCuentas`): importe de 24 (verde si entra), descripción y «Depósito · fecha»;
/// Detalles (Fecha, Cuenta, Categoría o cuenta, importe, Saldo después, Origen) y Conciliación (conciliado,
/// emparejado con el banco o registrado a mano).
private struct BankMovementInspector: View {
    let movement: BankMovement
    let account: Account?
    let status: (text: String, color: Color)

    var body: some View {
        let isDeposit = movement.deposit > 0
        let amount = max(movement.deposit, movement.withdrawal)
        let kind = isDeposit ? String(localized: "Depósito") : String(localized: "Retiro")
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: isDeposit ? "+\(amount.money)" : "−\(amount.money)")
                .font(.amount(24)).foregroundStyle(isDeposit ? Palette.positive : Palette.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(movement.memo).font(.body).foregroundStyle(Palette.ink)
            Text(verbatim: "\(kind) · \(movement.date.shortDate)").font(.subheadline).foregroundStyle(Palette.ink2)
        }
        .accessibilityElement(children: .combine)
        MacInspectorSection(title: String(localized: "Detalles")) {
            MacInspectorRow(String(localized: "Fecha"), value: movement.date.shortDate)
            if let account { MacInspectorRow(String(localized: "Cuenta"), value: account.maskedName) }
            MacInspectorRow(String(localized: "Categoría o cuenta"), value: movement.counterpart)
            MacInspectorRow(kind, value: amount.money)
            MacInspectorRow(String(localized: "Saldo después"), value: movement.balance.money, bold: true)
            if let entry = movement.entry {
                MacInspectorRow(String(localized: "Origen"), value: "\(entry.source.title) · #\(entry.number)")
            }
        }
        MacInspectorSection(title: String(localized: "Conciliación")) {
            MacInspectorRow(label: String(localized: "Estado")) {
                StatusChip(text: status.text, foreground: Palette.ink2, compact: true, dot: status.color)
            }
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
#endif
