#if os(macOS)
import ChirograCore
import ChirograData
import SwiftData
import SwiftUI

/// Mac: bandeja «Por revisar» como tabla + inspector (no hay tablero del Mac: sigue `BancaCuentas` y `iPadBanca`).
/// Tabla Fecha · Descripción · Cuenta · Propuesta · Importe con el filtro Por revisar · Revisados · Excluidos y la
/// cuenta; el inspector muestra el movimiento con su sugerencia y los botones: aceptarla, «Revisar…» (la hoja de
/// revisión), crear una regla, excluir o, si ya se revisó, devolverlo a la bandeja. En la barra, «Aceptar sugeridas»
/// e «Importar extracto» (también arrastrando el archivo a la tabla).
struct BankInboxTablePage: View {
    static let isReady = true
    @Binding var selection: UUID?
    @State private var choice = BankInboxChoice()

    var body: some View {
        BankInboxTableContent(selection: $selection, current: choice, choice: $choice)
    }
}

/// La tabla de `BankInboxTablePage` con los movimientos del filtro y la cuenta elegidos (`BankInboxChoice`). Antes
/// leía todos los movimientos, en cualquier estado, y filtraba en memoria (revisión del 10-dic).
private struct BankInboxTableContent: View {
    @Binding var selection: UUID?
    let current: BankInboxChoice
    @Binding var choice: BankInboxChoice
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery private var transactions: [BankTransaction]
    /// Los por revisar de la cuenta: «Aceptar sugeridas», el siguiente tras registrar uno y el recuento del filtro.
    @CompanyQuery private var pending: [BankTransaction]
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @CompanyQuery private var invoices: [Invoice]
    @CompanyQuery private var bills: [Bill]
    @State private var query = ""
    @State private var reviewing: BankTransaction?
    @State private var importing: BankImportRequest?
    @State private var ruleDraft: BankRuleDraftRequest?
    /// «Excluir»: se pregunta el motivo (1.2).
    @State private var excluding: BankTransaction?
    @State private var errorMessage: String?
    // 1.5: de qué banco llegó cada movimiento (columna «Origen», canvas `MacBanca`).
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \BankConnection.connectedAt) private var connections: [BankConnection]

    init(selection: Binding<UUID?>, current: BankInboxChoice, choice: Binding<BankInboxChoice>) {
        _selection = selection
        self.current = current
        _choice = choice
        _transactions = CompanyQuery(filter: current.filter.predicate(accountID: current.accountID), sort: BankInboxFilter.sort)
        _pending = CompanyQuery(filter: BankInboxFilter.pending.predicate(accountID: current.accountID), sort: BankInboxFilter.sort)
    }

    private var filter: BankInboxFilter { current.filter }
    private var accountID: UUID? { current.accountID }

    var body: some View {
        let context = BankInboxContext(books: Bookkeeper(context: modelContext), accounts: accounts, invoices: invoices, bills: bills)
        // La cuenta corta en la tabla («••4821»), como el segmentado del iPad: el nombre completo empujaba el importe.
        let names = Dictionary(accounts.map { ($0.id, $0.last4.isEmpty ? $0.name : "••\($0.last4)") }, uniquingKeysWith: { first, _ in first })
        let fullNames = Dictionary(accounts.map { ($0.id, $0.maskedName) }, uniquingKeysWith: { first, _ in first })
        let banks = Dictionary(feeds.compactMap { feed in
            feed.accountID.flatMap { id in connections.first { $0.id == feed.connectionID }.map { (id, $0) } }
        }, uniquingKeysWith: { first, _ in first })
        let rows = transactions.filter { BankInboxSearch.matches($0, query) }.enumerated().map { index, transaction in
            BankInboxRow(transaction: transaction, order: index, accountName: names[transaction.accountID ?? UUID()] ?? "—",
                         accountFullName: fullNames[transaction.accountID ?? UUID()] ?? "—",
                         suggestion: context.suggestion(for: transaction),
                         bank: transaction.source == .plaid ? banks[transaction.accountID ?? UUID()] : nil)
        }
        MacTablePage(
            title: String(localized: "Por revisar"),
            subtitle: String(localized: "Banca · \(pending.count) por revisar"),
            rows: rows, footer: String(localized: "\(rows.count) movimientos"),
            query: $query, searchPrompt: Text("Descripción o monto"),
            selection: $selection, sortOrder: [KeyPathComparator(\BankInboxRow.order)],
            addTitle: String(localized: "Importar extracto"), onAdd: { importing = BankImportRequest(file: nil) },
            onOpen: { if $0.transaction.isPending { reviewing = $0.transaction } },
            empty: empty(filter: filter, total: rows.isEmpty ? count(BankTransaction.visible(), in: context) : rows.count),
            inspectorTitle: { _ in String(localized: "Movimiento") },
            inspectorPlaceholder: String(localized: "Selecciona un movimiento para revisarlo.")
        ) {
            TableColumn("Fecha", value: \.order) { MacCellText(text: $0.transaction.date.dayMonth) }.width(min: 46, ideal: 52, max: 90)
            // 1.5 (canvas `MacRevisar`): el logo de 16 pt, el nombre y, en gris, el texto del banco.
            TableColumn("Descripción", value: \.title) { row in
                HStack(spacing: 8) {
                    MerchantPlate(transaction: row.transaction, size: 16)
                    Text(row.title).lineLimit(1).layoutPriority(1)
                    if let raw = row.transaction.bankText { MacCellText(text: raw).font(.subheadline).lineLimit(1) }
                }
            }
            // Anchos ideales que caben con el inspector abierto en la ventana de 1280 pt: con 220/100/140 la tabla
            // pasaba de su sitio y el importe se cortaba a la derecha (QA 1.5).
            .width(min: 140, ideal: 170)
            TableColumn("Origen", value: \.origin) { row in
                HStack(spacing: 6) {
                    if let bank = row.bank {
                        BankLogo(connection: bank, size: 14)
                    } else {
                        Image(systemName: "doc").font(.caption).foregroundStyle(Palette.ink2).accessibilityHidden(true)
                    }
                    MacCellText(text: row.origin)
                }
            }
            .width(min: 70, ideal: 90, max: 180)
            TableColumn("Cuenta", value: \.accountName) { MacCellText(text: $0.accountName) }.width(min: 46, ideal: 56, max: 180)
            TableColumn(filter == .pending ? "Propuesta" : "Estado", value: \.statusText) { row in
                MacCellStatus(chip: StatusChip(text: row.statusText, foreground: row.statusColor, compact: true, dot: row.dot))
            }
            .width(min: 100, ideal: 120)
            TableColumn("Importe", value: \.amount) { row in
                MacCellText(text: row.transaction.signedAmount, color: row.transaction.amountColor).monospacedDigit()
            }
            .width(min: 72, ideal: 88, max: 140)
            .alignment(.trailing)
        } filter: {
            HStack(spacing: 12) {
                MacTableFilter(title: String(localized: "Filtrar"), options: BankInboxFilter.allCases, selection: $choice.filter,
                               label: \.localizedTitle) { option in
                    option == .pending ? pending.count : count(option.predicate(accountID: accountID), in: context)
                }
                Picker("Cuenta", selection: $choice.accountID) {
                    Text("Todas las cuentas").tag(UUID?.none)
                    ForEach(accounts.filter { ($0.subtype == .bank || $0.subtype == .creditCard) && !$0.isArchived }) {
                        Text($0.maskedName).tag(Optional($0.id))
                    }
                }
                .pickerStyle(.menu)
                .fixedSize()
                Spacer(minLength: 0)
            }
        } inspector: { row in
            BankInboxInspector(row: row)
        } actions: { row in
            actions(for: row, context: context)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    SubscriptionStore.shared.whenWritable {
                        let result = BankReview.acceptAll(pending, context: context)
                        if let error = result.error { errorMessage = error.localizedDescription }
                    }
                } label: {
                    Label("Aceptar sugeridas", systemImage: "checkmark.circle").labelStyle(.titleAndIcon)
                }
                .help("Registra todos los movimientos que tienen una propuesta")
                .disabled(!pending.contains { context.suggestion(for: $0).isActionable })
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, let file = try? BankImportFile.load(url) else { return false }
            importing = BankImportRequest(file: file)
            return true
        }
        .sheet(item: $reviewing) { BankReviewSheet(start: $0).editorSheetSizing() }
        .bankExclusionDialog($excluding) { target, reason in
            act { try Bookkeeper(context: modelContext).ignore(target, reason: reason) } then: { selectNext(after: target) }
        }
        .sheet(item: $importing) { request in
            NavigationStack { BankImportView(initialFile: request.file, preferredAccountID: accountID) }.editorSheetSizing()
        }
        .sheet(item: $ruleDraft) { request in
            NavigationStack { BankRuleEditorView(draft: request.input) }.editorSheetSizing()
        }
        .failureAlert($errorMessage)
        #if DEBUG
        .task {
            try? await Task.sleep(for: .seconds(1))
            if let file = QABanking.importFile { importing = BankImportRequest(file: file) }
            if let index = QABanking.reviewIndex, pending.indices.contains(index) { reviewing = pending[index] }
            if UserDefaults.standard.bool(forKey: "qa.aceptarSugeridas") { _ = BankReview.acceptAll(pending, context: context) }
        }
        #endif
    }

    @ViewBuilder
    private func actions(for row: BankInboxRow, context: BankInboxContext) -> some View {
        let transaction = row.transaction
        if transaction.isPending {
            if row.suggestion.isActionable {
                Button(row.suggestion.acceptTitle) {
                    act { try BankReview.accept(row.suggestion, for: transaction, books: context.books) } then: { selectNext(after: transaction) }
                }
                .buttonStyle(.primary)
                .keyboardShortcut(.defaultAction)
                Button("Revisar…") { reviewing = transaction }.buttonStyle(.secondary)
            } else {
                Button("Revisar…") { reviewing = transaction }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
            }
            HStack {
                Button("Crear regla…") { ruleDraft = BankRuleDraftRequest(input: draftRule(for: transaction)) }.buttonStyle(.secondary)
                Button("Excluir", role: .destructive) { excluding = transaction }
                .buttonStyle(.destructive)
            }
        } else {
            Button("Devolver a la bandeja") { act { try context.books.returnToInbox(transaction) } then: {} }.buttonStyle(.secondary)
        }
    }

    private func draftRule(for transaction: BankTransaction) -> BankRuleInput {
        let text = BankRuleDraft.matchText(from: transaction.details)
        return BankRuleInput(name: text, matchText: text, amountSign: transaction.amount < 0 ? .outflow : .inflow,
                             targetAccountID: transaction.categoryAccountID, vendorID: transaction.vendorID)
    }

    private func selectNext(after transaction: BankTransaction) {
        selection = BankReview.next(after: transaction, in: pending.filter { $0.id != transaction.id })?.id
    }

    /// Cuántos hay sin traerlos (`fetchCount`).
    private func count(_ predicate: Predicate<BankTransaction>, in context: BankInboxContext) -> Int {
        (try? context.books.count(BankTransaction.self, predicate)) ?? 0
    }

    private func act(_ body: () throws -> Void, then: () -> Void) {
        SubscriptionStore.shared.whenWritable {
            do { try body(); then() } catch { errorMessage = error.localizedDescription }
        }
    }

    private func empty(filter: BankInboxFilter, total: Int) -> MacTableEmpty {
        if total == 0 {
            return MacTableEmpty(systemImage: "tray", title: String(localized: "Aún no has importado movimientos"),
                                 message: String(localized: "Baja el extracto de tu banco en CSV u OFX y arrástralo aquí: verás cada movimiento con lo que la app propone para registrarlo."),
                                 actionTitle: String(localized: "Importar extracto"), action: { importing = BankImportRequest(file: nil) }, isGuide: true)
        }
        if !query.isEmpty {
            return MacTableEmpty(title: String(localized: "Sin resultados"), message: String(localized: "Ningún movimiento coincide con la búsqueda."),
                                 actionTitle: String(localized: "Quitar búsqueda"), action: { query = "" })
        }
        return filter == .pending
            ? MacTableEmpty(systemImage: "checkmark.circle", title: String(localized: "Todo revisado"),
                            message: String(localized: "No queda nada por revisar. Importa el próximo extracto cuando lo tengas."))
            : MacTableEmpty(systemImage: "tray", title: String(localized: "Nada por aquí todavía"), message: "")
    }
}

/// Fila de la tabla. Claves de orden `nonisolated` (REDISEÑO-NATIVO §5).
nonisolated struct BankInboxRow: Identifiable {
    let transaction: BankTransaction
    let id: UUID
    let order: Int
    let title: String
    let accountName: String
    let accountFullName: String
    let amount: Int64
    let statusText: String
    let statusColor: Color
    let dot: Color
    let suggestion: BankSuggestion
    /// 1.5: el banco conectado del que llegó, o `nil` si vino de un archivo o se escribió a mano.
    let bank: BankConnection?
    /// «Ribera Bank», «Archivo OFX», «Archivo CSV» o «A mano».
    let origin: String

    @MainActor
    init(transaction: BankTransaction, order: Int, accountName: String, accountFullName: String, suggestion: BankSuggestion,
         bank: BankConnection? = nil) {
        self.transaction = transaction
        self.bank = bank
        origin = switch transaction.source {
        case .plaid: bank?.institutionName ?? String(localized: "Banco conectado")
        case .ofx: String(localized: "Archivo OFX")
        case .csv: String(localized: "Archivo CSV")
        case .manual: String(localized: "A mano")
        }
        id = transaction.id
        self.order = order
        title = transaction.shownTitle
        self.accountName = accountName
        self.accountFullName = accountFullName
        amount = transaction.amount
        self.suggestion = suggestion
        if transaction.isPending {
            statusText = suggestion.title
            statusColor = suggestion.textColor
            dot = suggestion.dotColor
        } else {
            statusText = transaction.statusWithReason
            statusColor = Palette.ink2
            dot = transaction.statusDot
        }
    }
}

/// Inspector del movimiento (1.5, canvas `MacRevisar`): fecha y cuenta, el logo junto al nombre, el importe, el texto
/// del banco y de dónde llegó; la sugerencia, cómo lo marca el banco y los detalles.
private struct BankInboxInspector: View {
    let row: BankInboxRow

    var body: some View {
        let transaction = row.transaction
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: "\(transaction.date.shortDate) · \(row.accountFullName)").font(.subheadline).foregroundStyle(Palette.ink2)
            HStack(spacing: 10) {
                MerchantPlate(transaction: transaction)
                Text(transaction.shownTitle).font(.title3.weight(.bold)).foregroundStyle(Palette.ink).lineLimit(2)
            }
            .padding(.top, 6)
            Text(verbatim: transaction.signedAmount).font(.amount(24)).foregroundStyle(transaction.amountColor)
                .lineLimit(1).minimumScaleFactor(0.6)
                .padding(.top, 4)
            if let raw = transaction.bankText {
                Text(raw).font(.subheadline.monospaced()).foregroundStyle(Palette.ink2)
            }
            HStack(spacing: 5) {
                Image(systemName: transaction.source == .plaid ? "link" : "doc").fontWeight(.semibold).accessibilityHidden(true)
                Text(transaction.originText(bank: row.bank?.institutionName))
            }
            .font(.subheadline).foregroundStyle(Palette.ink2)
            .padding(.top, 2)
        }
        .accessibilityElement(children: .combine)
        if transaction.isPending {
            MacInspectorSection(title: String(localized: "Sugerencia")) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        StatusDot(color: row.suggestion.dotColor)
                        Text(row.suggestion.title).foregroundStyle(row.suggestion.textColor).fontWeight(.semibold)
                    }
                    Text(row.suggestion.reason).font(.subheadline).foregroundStyle(Palette.ink2)
                    if let plaid = transaction.plaidCategoryTitle {
                        Text("El banco lo marca como «\(plaid)».").font(.subheadline).foregroundStyle(Palette.ink2).padding(.top, 2)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        MacInspectorSection(title: String(localized: "Del banco")) {
            MacInspectorRow(String(localized: "Fecha"), value: transaction.date.shortDate)
            MacInspectorRow(String(localized: "Cuenta"), value: row.accountFullName)
            if !transaction.payee.isEmpty, transaction.payee != transaction.details {
                MacInspectorRow(String(localized: "Beneficiario"), value: transaction.payee)
            }
            if !transaction.memo.isEmpty { MacInspectorRow(String(localized: "Nota"), value: transaction.memo) }
            if !transaction.checkNumber.isEmpty { MacInspectorRow(String(localized: "Cheque"), value: transaction.checkNumber) }
            MacInspectorRow(String(localized: "Origen"), value: row.origin)
            MacInspectorRow(String(localized: "Importado"), value: transaction.importedAt.shortDate)
        }
        MacInspectorSection(title: String(localized: "Estado")) {
            MacInspectorRow(label: String(localized: "Estado")) {
                StatusChip(text: transaction.statusTitle, foreground: Palette.ink2, compact: true, dot: transaction.statusDot)
            }
            if let reviewed = transaction.reviewedAt { MacInspectorRow(String(localized: "Revisado"), value: reviewed.shortDate) }
        }
    }
}
#endif
