#if os(macOS)
import ChirograCore
import ChirograData
import SwiftData
import SwiftUI

// MARK: - Mac: la cuenta elegida en Banca (canvas «Chirogra — 1.5», `MacBanca`)

/// Inspector de Banca sin movimiento elegido: la cuenta de la tarjeta elegida. Con banco conectado, «Saldo según el
/// banco» con su estado, la diferencia con los libros explicada (la misma frase que la ficha del iPhone) y el banco, con
/// «Trae desde» y «Gestionar bancos…». Si la cuenta entra por archivo, hasta qué día llega el último y «Conectar
/// banco…».
struct BankAccountInspector: View {
    let account: Account
    /// El saldo en libros de la tarjeta de la cuenta (la tarjeta de crédito, en negativo).
    let cashBalance: Int64
    let connect: () -> Void
    let manageBanks: () -> Void
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \BankConnection.connectedAt) private var connections: [BankConnection]
    @CompanyQuery(filter: BankTransaction.visible(#Predicate { $0.statusRaw == "toReview" })) private var pending: [BankTransaction]
    @State private var sync = BankFeedSync.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Saldo en libros").font(.label).foregroundStyle(Palette.ink2)
                Text(cashBalance.money).font(.amount(24)).foregroundStyle(Palette.ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            let feed = BankFeedRules.feed(for: account.id, feeds: feeds, connections: connections)
            if let feed, let connection = connections.first(where: { $0.id == feed.connectionID && $0.status != .disconnected }) {
                connected(feed: feed, connection: connection)
            } else if account.subtype == .bank || account.subtype == .creditCard {
                byFile
            }
        }
    }

    private var liability: Bool { account.type == .liability }

    @ViewBuilder
    private func connected(feed: BankFeed, connection: BankConnection) -> some View {
        if let bank = feed.currentBalance {
            // El banco da lo que se debe en positivo en la tarjeta; aquí, como la tarjeta de la cuenta.
            let bankCash = liability ? -bank : bank
            let gap = BankBalanceGap(account: account, booksBalance: liability ? -cashBalance : cashBalance, bank: bank,
                                     pending: pending)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Saldo según el banco").foregroundStyle(Palette.ink)
                        BankStateLine(state: sync.liveState(of: connection))
                    }
                    Spacer(minLength: 8)
                    Text(bankCash.money).monospacedDigit().foregroundStyle(Palette.ink)
                }
                .padding(.vertical, 8)
                .accessibilityElement(children: .combine)
                Divider()
                if gap.difference == 0 {
                    HStack(spacing: 5) {
                        StatusDot(color: Palette.green)
                        Text("Tus libros y el banco coinciden").foregroundStyle(Palette.positive)
                    }
                    .padding(.vertical, 8)
                } else {
                    HStack {
                        Text("Diferencia").foregroundStyle(Palette.ink)
                        Spacer(minLength: 8)
                        Text(abs(gap.difference).money).monospacedDigit().fontWeight(.semibold)
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 2)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            if gap.difference != 0 {
                Text(verbatim: gap.explanation(from: feed.importFrom))
                    .font(.subheadline).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, -6)
            }
        }
        Divider()
        VStack(alignment: .leading, spacing: 8) {
            Text("Banco conectado").font(.label).foregroundStyle(Palette.ink2).accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                BankLogo(connection: connection, size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: connection.institutionName).fontWeight(.semibold).foregroundStyle(Palette.ink)
                    Text(verbatim: feed.displayName).font(.subheadline).foregroundStyle(Palette.ink2).lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            HStack {
                Text("Trae desde").foregroundStyle(Palette.ink2)
                Spacer(minLength: 8)
                Text(feed.importFrom.formatted(.appDateTime.day().month(.abbreviated).year())).foregroundStyle(Palette.ink)
            }
            .accessibilityElement(children: .combine)
            Button("Gestionar bancos…", action: manageBanks)
                .buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
    }

    /// «Esta cuenta entra por archivo. El último que importaste llega al 14 nov.» y «Conectar banco…».
    @ViewBuilder
    private var byFile: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if let last = lastImported {
                    Text("Esta cuenta entra por archivo. El último que importaste llega al \(last.dayMonth).")
                } else {
                    Text("Los movimientos de esta cuenta entran importando un archivo CSV u OFX, o conectando el banco.")
                }
            }
            .font(.subheadline).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
            Button { connect() } label: { Label("Conectar banco…", systemImage: "link") }
                .buttonStyle(.bordered).buttonBorderShape(.capsule)
                .fontWeight(.semibold)
        }
    }

    /// El día del último movimiento importado a mano (CSV u OFX) de esta cuenta.
    private var lastImported: Date? {
        let accountID: UUID? = account.id
        let plaid = BankSourceKind.plaid.rawValue
        var descriptor = FetchDescriptor<BankTransaction>(
            predicate: #Predicate { $0.accountID == accountID && $0.sourceRaw != plaid },
            sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 1
        return (try? modelContext.fetch(descriptor))?.first?.date
    }
}

// MARK: - Mac: Banca › Bancos conectados (canvas «Chirogra — 1.5», `MacBancos`, `MacReentrar`, `MacSinSesion`)

/// Una fila de la tabla de bancos: el banco (con sus cuentas debajo) o una cuenta del banco.
nonisolated struct MacBankRow: Identifiable {
    let id: UUID
    let order: Int
    /// La fila del banco.
    let connection: BankConnection?
    /// La fila de una cuenta del banco, y su banco.
    let feed: BankFeed?
    let parent: BankConnection?
    let name: String
    let kind: String
    let destination: String
    let fromSort: Date
    let balanceSort: Int64
    let balanceText: String
    let brought: Bool
    var children: [MacBankRow]?

    @MainActor
    init(connection: BankConnection, order: Int, children: [MacBankRow]) {
        id = connection.id
        self.order = order
        self.connection = connection
        feed = nil
        parent = nil
        name = connection.institutionName.isEmpty ? String(localized: "Banco") : connection.institutionName
        kind = ""
        destination = ""
        fromSort = .distantPast
        balanceSort = 0
        balanceText = ""
        brought = true
        self.children = children
    }

    @MainActor
    init(feed: BankFeed, parent: BankConnection, order: Int, account: Account?) {
        id = feed.id
        self.order = order
        connection = nil
        self.feed = feed
        self.parent = parent
        name = feed.displayName
        kind = switch (feed.plaidType, feed.plaidSubtype) {
        case ("credit", _): String(localized: "Tarjeta")
        case (_, "savings"), (_, "money market"), (_, "cd"): String(localized: "Ahorro")
        case (_, "checking"): String(localized: "Cheques")
        default: String(localized: "Cuenta")
        }
        brought = account != nil
        destination = account?.maskedName ?? String(localized: "No traer")
        fromSort = brought ? feed.importFrom : .distantPast
        // Lo que se debe en la tarjeta, en negativo como en los libros.
        let balance = feed.currentBalance.map { feed.isCreditCard ? -$0 : $0 }
        balanceSort = balance ?? 0
        balanceText = brought ? (balance?.money ?? "—") : "—"
        children = nil
    }
}

/// Los bancos de la empresa en una tabla: cada banco con su estado («Volver a entrar» si lo pide) y debajo sus cuentas,
/// con adónde va cada una en los libros y desde cuándo se trae (se cambia ahí mismo y se guarda al momento) y el saldo
/// según el banco. El inspector, el banco elegido: su conexión, «Actualizar ahora» y «Desconectar…»; sin sesión en este
/// Mac, o si lo conectó otra cuenta, se ve y no se toca.
struct MacConnectedBanksPage: View {
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery(sort: \BankConnection.connectedAt) private var connections: [BankConnection]
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @CompanyQuery(filter: BankTransaction.visible(#Predicate { $0.sourceRaw == "plaid" })) private var plaid: [BankTransaction]
    /// Los movimientos sin cuenta: lo saltado por repetido al volver a conectar (`BankTransaction.isOverlapMark`).
    @CompanyQuery(filter: #Predicate<BankTransaction> { $0.accountID == nil }) private var overlapMarks: [BankTransaction]
    @State private var sync = BankFeedSync.shared
    @State private var subscription = SubscriptionStore.shared
    @State private var selection: UUID?
    /// El banco cuya lista «Saltados por repetidos» está abierta.
    @State private var showingSkipped: BankConnection?
    @State private var query = ""
    @State private var connecting = false
    @State private var reconnecting: BankConnection?
    @State private var choosingAccounts: BankConnection?
    @State private var disconnecting: BankConnection?
    @State private var importing: BankImportRequest?
    @State private var showsPlans = false
    @State private var errorMessage: String?
    /// «Traer desde» que se está cambiando (con su calendario): la cuenta del banco y la fecha elegida.
    @State private var editingDate: UUID?
    @State private var pickedDate = Date()

    private var shown: [BankConnection] { connections.filter { $0.status != .disconnected } }
    private var limit: Int { subscription.plan == .accountant ? 25 : 10 }
    private var noSession: Bool { shown.contains { sync.access(to: $0) == .noSession } }
    private var canAdd: Bool { shown.count < limit && !noSession }

    /// «2 de 10 bancos · solo lectura»; el número, solo con un plan que trae el banco (revisión 3).
    private var subtitle: String {
        guard BankPlanCount.shows(subscription) else {
            return noSession ? String(localized: "Sin sesión en este Mac") : String(localized: "Solo lectura")
        }
        return noSession ? String(localized: "\(shown.count) de \(limit) bancos · sin sesión en este Mac")
            : String(localized: "\(shown.count) de \(limit) bancos · solo lectura")
    }

    var body: some View {
        let rows = rows()
        MacTablePage(
            title: String(localized: "Bancos conectados"),
            subtitle: subtitle,
            rows: rows, footer: footer,
            query: $query, searchPrompt: Text("Banco o cuenta"),
            selection: $selection, sortOrder: [KeyPathComparator(\MacBankRow.order)],
            addTitle: canAdd ? String(localized: "Conectar otro banco") : "", onAdd: { connecting = true },
            empty: shown.isEmpty
                ? MacTableEmpty(systemImage: "link", title: String(localized: "Ningún banco conectado"),
                                message: String(localized: "Los movimientos que ya trajiste siguen en tus libros. Conecta un banco para que vuelvan a llegar solos."),
                                actionTitle: String(localized: "Conectar banco"), action: { connecting = true }, isGuide: true)
                : MacTableEmpty(title: String(localized: "Sin resultados"), message: String(localized: "Ningún banco ni cuenta coincide con la búsqueda."),
                                actionTitle: String(localized: "Quitar búsqueda"), action: { query = "" }),
            children: \.children,
            inspectorTitle: { row in bank(of: row)?.institutionName ?? shown.first?.institutionName ?? String(localized: "Banco") },
            inspectorPlaceholder: String(localized: "Selecciona un banco para ver su conexión."),
            // Sin nada elegido, el primer banco (canvas `MacBancos`).
            emptyInspector: shown.first.map { AnyView(inspector($0)) }
        ) {
            // En la fila del banco, el nombre en la primera columna y su estado (y «Volver a entrar») en las de las
            // cuentas, que ahí van vacías: en la primera no cabían el nombre y el estado.
            TableColumn("Cuenta del banco", value: \.name) { row in
                if let connection = row.connection {
                    HStack(spacing: 8) {
                        BankLogo(connection: connection, size: 20)
                        Text(verbatim: row.name).fontWeight(.semibold).lineLimit(1)
                    }
                } else {
                    Text(verbatim: row.name).lineLimit(1).opacity(row.brought ? 1 : 0.55)
                }
            }
            .width(min: 140, ideal: 186)
            TableColumn("Tipo", value: \.kind) { MacCellText(text: $0.kind) }
                .width(min: 50, ideal: 60, max: 110)
            TableColumn("Va a, en tus libros", value: \.destination) { row in
                if let connection = row.connection {
                    bankState(connection)
                } else if let feed = row.feed, let parent = row.parent {
                    destinationCell(row, feed: feed, connection: parent)
                }
            }
            .width(min: 120, ideal: 160, max: 280)
            TableColumn("Traer desde", value: \.fromSort) { row in
                if let connection = row.connection {
                    reenterButton(connection)
                } else if let feed = row.feed, let parent = row.parent, row.brought {
                    fromCell(feed, connection: parent)
                }
            }
            .width(min: 96, ideal: 108, max: 180)
            TableColumn("Saldo según el banco", value: \.balanceSort) { row in
                if row.feed != nil {
                    MacCellText(text: row.balanceText, color: row.brought ? Palette.ink : Palette.ink2).monospacedDigit()
                }
            }
            .width(min: 96, ideal: 122, max: 170)
            .alignment(.trailing)
        } filter: {
            if noSession {
                BankAccessCard(kind: .noSessionBanks)
                    .frame(maxWidth: 620, alignment: .leading)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            } else if shown.count >= limit {
                limitCard
            }
        } inspector: { row in
            if let connection = bank(of: row) { inspector(connection) }
        } actions: { _ in
            EmptyView()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { importing = BankImportRequest(file: nil) } label: {
                    Label("Importar CSV u OFX", systemImage: "square.and.arrow.down").labelStyle(.titleAndIcon)
                }
                .help("Importa un extracto CSV, OFX o QFX")
            }
        }
        .task { await sync.syncAll(context: modelContext, automatic: true) }
        .sheet(isPresented: $connecting) { BankConnectFlow(reconnect: nil) }
        .sheet(item: $reconnecting) { BankConnectFlow(reconnect: $0) }
        .sheet(item: $choosingAccounts) { BankConnectFlow(newAccountsFor: $0) }
        .sheet(item: $importing) { request in
            NavigationStack { BankImportView(initialFile: request.file) }.editorSheetSizing()
        }
        .sheet(isPresented: $showsPlans) {
            BankPlansSheet(origin: .settings) { showsPlans = false }
        }
        .sheet(item: $showingSkipped) { connection in
            NavigationStack {
                OverlapSkippedList(connection: connection)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Listo") { showingSkipped = nil } }
                    }
            }
            .frame(minWidth: 520, idealWidth: 560, minHeight: 420, idealHeight: 480)
        }
        #if DEBUG
        .task {
            guard QABanking.skippedStep > 0 else { return }
            try? await Task.sleep(for: .seconds(1))
            showingSkipped = shown.first { skippedCount($0) > 0 }
        }
        #endif
        .alert(Text("¿Desconectar \(disconnecting?.institutionName ?? "")?"),
               isPresented: Binding(get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } })) {
            Button("Desconectar", role: .destructive) {
                if let connection = disconnecting { Task { await disconnect(connection) } }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Chirogra deja de leer este banco. Los \(disconnecting.map(broughtCount) ?? 0) movimientos ya traídos se quedan en tus libros.")
        }
        .failureAlert($errorMessage)
    }

    // MARK: Filas

    private func rows() -> [MacBankRow] {
        let text = query.trimmingCharacters(in: .whitespaces)
        return shown.enumerated().compactMap { index, connection in
            let all = feeds.filter { $0.connectionID == connection.id }
            let bankMatches = text.isEmpty || connection.institutionName.localizedStandardContains(text)
            let mine = all.filter { bankMatches || $0.displayName.localizedStandardContains(text) }
            guard bankMatches || !mine.isEmpty else { return nil }
            let children = mine.enumerated().map { offset, feed in
                MacBankRow(feed: feed, parent: connection, order: offset,
                           account: feed.accountID.flatMap { id in accounts.first { $0.id == id } })
            }
            return MacBankRow(connection: connection, order: index, children: children)
        }
    }

    /// El banco de una fila (el suyo, o el de la cuenta).
    private func bank(of row: MacBankRow?) -> BankConnection? {
        guard let row else { return nil }
        return row.connection ?? row.parent
    }

    private var footer: String {
        if noSession {
            return String(localized: "Sin sesión en este Mac: aquí ves tus bancos y adónde va cada cuenta. Los cambios se hacen con sesión iniciada.")
        }
        return String(localized: "Solo lectura: Chirogra ve movimientos y saldos, no mueve dinero. Hasta 10 bancos con Chirogra + Bank y 25 con Chirogra para contadores.")
    }

    private var limitCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                StatusDot(color: Palette.orange)
                Text("Llegaste al tope de tu plan").foregroundStyle(Palette.warning)
            }
            .font(.subheadline)
            Text(limit >= 25
                 ? String(localized: "Chirogra para contadores llega a 25 bancos. Desconecta uno que ya no uses para conectar otro.")
                 : String(localized: "Chirogra + Bank llega a 10 bancos. Desconecta uno que ya no uses, o pasa a Chirogra para contadores, que llega a 25."))
                .foregroundStyle(Palette.ink2)
            if limit < 25 {
                Button("Ver planes") { showsPlans = true }.buttonStyle(.link).padding(.top, 2)
            }
        }
        .padding(12)
        .frame(maxWidth: 620, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    // MARK: Celdas

    /// «● Al día · hace 5 min» del banco.
    private func bankState(_ connection: BankConnection) -> some View {
        let access = sync.access(to: connection)
        return BankStateLine(state: sync.liveState(of: connection),
                             detail: access == .otherAccount ? " · " + String(localized: "de otra cuenta de Chirogra") : nil)
    }

    /// «Volver a entrar» si el banco lo pide y es de esta cuenta.
    @ViewBuilder
    private func reenterButton(_ connection: BankConnection) -> some View {
        if sync.liveState(of: connection) == .needsLogin, sync.access(to: connection) == .full {
            Button("Volver a entrar") { reconnecting = connection }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
                .fontWeight(.semibold)
        }
    }

    /// «Va a, en tus libros»: un menú con las cuentas que cuadran, «Crear cuenta nueva» y «No traer»; sin poder tocarlo,
    /// el texto.
    @ViewBuilder
    private func destinationCell(_ row: MacBankRow, feed: BankFeed, connection: BankConnection) -> some View {
        if sync.access(to: connection) == .full {
            Picker(selection: Binding(get: { choice(of: feed) }, set: { pick($0, for: feed, connection: connection) })) {
                ForEach(candidates(for: feed)) { account in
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
            // Sin el relleno gris de botón en cada fila (canvas `.pop`: el texto y la flecha).
            .buttonStyle(.borderless)
            .tint(row.brought ? Palette.ink : Palette.ink2)
        } else {
            MacCellText(text: row.destination, color: Palette.ink2)
        }
    }

    /// «Traer desde»: la fecha, que abre un calendario; se guarda con «Listo» (cada día de más volvería a traer todo).
    @ViewBuilder
    private func fromCell(_ feed: BankFeed, connection: BankConnection) -> some View {
        let date = feed.importFrom.formatted(.appDateTime.day().month(.abbreviated).year())
        if sync.access(to: connection) == .full {
            Button {
                pickedDate = feed.importFrom
                editingDate = feed.id
            } label: {
                HStack(spacing: 4) {
                    Text(verbatim: date)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(Palette.ink2)
                }
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Palette.ink)
            .accessibilityLabel(Text("Traer desde"))
            .accessibilityValue(Text(verbatim: date))
            .popover(isPresented: Binding(get: { editingDate == feed.id }, set: { if !$0 { editingDate = nil } })) {
                VStack(alignment: .trailing, spacing: 10) {
                    DatePicker("Traer desde", selection: $pickedDate, in: ...Date.now, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                    Button("Listo") {
                        editingDate = nil
                        setDate(pickedDate, for: feed, connection: connection)
                    }
                    .keyboardShortcut(.defaultAction)
                }
                .padding(12)
            }
        } else {
            MacCellText(text: date, color: Palette.ink2)
        }
    }

    // MARK: Inspector

    @ViewBuilder
    private func inspector(_ connection: BankConnection) -> some View {
        let state = sync.liveState(of: connection)
        let access = sync.access(to: connection)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                StatusDot(color: state.dot)
                Text("\(Text(verbatim: state.word).foregroundStyle(state.textColor))\(Text(verbatim: stateDetail(state, access: access)).foregroundStyle(Palette.ink2))")
            }
            .accessibilityElement(children: .combine)
            MacInspectorSection(title: String(localized: "Conexión")) {
                MacInspectorRow(String(localized: "Conectado"), value: connectedText(connection, access: access))
                MacInspectorRow(String(localized: "Movimientos traídos"), value: "\(broughtCount(connection))")
                if skippedCount(connection) > 0 {
                    MacInspectorRow(String(localized: "Saltados por repetidos"), value: "\(skippedCount(connection))")
                }
                MacInspectorRow(String(localized: "Acceso"), value: String(localized: "Solo lectura · con Plaid"))
            }
            if skippedCount(connection) > 0 {
                Button("Ver saltados por repetidos…") { showingSkipped = connection }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
            switch access {
            case .full:
                if state == .needsLogin {
                    Button("Volver a entrar") { reconnecting = connection }.buttonStyle(.primaryCompact)
                } else {
                    Button {
                        Task { await sync.sync(connection, books: Bookkeeper(context: modelContext)) }
                    } label: {
                        Label("Actualizar ahora", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    .disabled(sync.syncing.contains(connection.serverID))
                }
                VStack(alignment: .leading, spacing: 6) {
                    if sync.hasNewAccounts(connection) {
                        HStack(spacing: 5) {
                            StatusDot(color: Palette.blue)
                            Text("\(connection.institutionName) tiene una cuenta nueva").foregroundStyle(Palette.info)
                        }
                        .font(.subheadline)
                    }
                    Button("Elegir otras cuentas…") { choosingAccounts = connection }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                    Text("Abre la ventana de Plaid para compartir más cuentas de este banco. Las que ya traes no cambian.")
                        .font(.subheadline).foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Al desconectar, Chirogra deja de leer este banco. Lo ya traído se queda en tus libros.")
                        .font(.subheadline).foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Desconectar…", role: .destructive) { disconnecting = connection }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                        .foregroundStyle(Palette.negative)
                }
            case .noSession:
                BankAccessCard(kind: .noSessionBank)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            case .otherAccount:
                BankAccessCard(kind: .otherAccount)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            }
        }
    }

    /// « · actualizado hace 5 min», y sin sesión « · actualizado hace 20 min, en otro aparato».
    private func stateDetail(_ state: BankLiveState, access: BankFeedSync.Access) -> String {
        guard case .upToDate(let date?) = state else { return state.when }
        let when = BankLiveState.relative(date)
        return " · " + (access == .noSession ? String(localized: "actualizado \(when), en otro aparato")
                        : String(localized: "actualizado \(when)"))
    }

    private func connectedText(_ connection: BankConnection, access: BankFeedSync.Access) -> String {
        let date = connection.connectedAt.formatted(.appDateTime.day().month(.abbreviated).year())
        return access == .otherAccount ? String(localized: "\(date) · por otra cuenta") : date
    }

    /// Solo lo que trajo este banco: tras reconectar, la cuenta tiene también lo del banco de antes.
    private func broughtCount(_ connection: BankConnection) -> Int {
        BankFeedRules.broughtCount(of: connection, feeds: feeds, connections: connections, transactions: plaid)
    }

    /// Lo que este banco se saltó por repetido al volver a conectarlo (revisión externa del 10-dic, 3).
    private func skippedCount(_ connection: BankConnection) -> Int {
        BankFeedRules.overlapSkipped(of: connection, feeds: feeds, connections: connections, marks: overlapMarks).count
    }

    // MARK: Cambios

    private func choice(of feed: BankFeed) -> BankFeedChoices.Choice {
        feed.accountID.map { .account($0) } ?? .skip
    }

    /// Cuentas de los libros del mismo tipo que no reciben ya los movimientos de otra cuenta de un banco conectado (la
    /// regla de los libros y de las tarjetas, `BankFeedRules.takenAccounts`: las de un banco desconectado quedan libres).
    private func candidates(for feed: BankFeed) -> [Account] {
        let subtype: AccountSubtype = feed.isCreditCard ? .creditCard : .bank
        let taken = BankFeedRules.takenAccounts(feeds: feeds, connections: connections, except: feed)
        return accounts.filter { $0.subtype == subtype && !$0.isArchived && !taken.contains($0.id) }
    }

    /// Lo guarda al momento, como el detalle del banco del iPad (`BankFeedChoices` con `autosave`). Traer una cuenta que no
    /// se traía o «Traer desde» más atrás vuelve a pedir el historial: lo de antes ya pasó sin entrar.
    private func pick(_ choice: BankFeedChoices.Choice, for feed: BankFeed, connection: BankConnection) {
        change(connection) { model, books in model.pick(choice, for: feed, books: books) }
    }

    private func setDate(_ date: Date, for feed: BankFeed, connection: BankConnection) {
        change(connection) { model, books in model.setDate(date, for: feed, books: books) }
    }

    private func change(_ connection: BankConnection, _ apply: (BankFeedChoices, Bookkeeper) -> Void) {
        SubscriptionStore.shared.whenWritable {
            let books = Bookkeeper(context: modelContext)
            let model = BankFeedChoices(connection: connection, autosave: true)
            model.load(books: books, isNew: false)
            apply(model, books)
            if let message = model.errorMessage { errorMessage = message }
            if model.refetchRequests > 0 {
                Task { await sync.restart(connection, books: Bookkeeper(context: modelContext)) }
            }
        }
    }

    private func disconnect(_ connection: BankConnection) async {
        do {
            try await sync.disconnect(connection, books: Bookkeeper(context: modelContext))
            if bank(of: currentSelection) == connection { selection = nil }
        } catch {
            errorMessage = BankText.message(for: error)
        }
    }

    private var currentSelection: MacBankRow? {
        rows().flatMap { [$0] + ($0.children ?? []) }.first { $0.id == selection }
    }
}
#endif
