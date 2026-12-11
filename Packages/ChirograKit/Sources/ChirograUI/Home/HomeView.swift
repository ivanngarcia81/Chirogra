import Charts
import ChirograCore
import ChirograData
import SwiftData
import SwiftUI

/// Inicio.
/// - iPhone (y la columna estrecha del iPad): tablero `Home` / `HomeOscuro`. Subtítulo «Empresa · Mes ▾» que elige el
///   mes, una sola tarjeta de resumen (efectivo y, debajo, ingresos · gastos · ganancia), acciones rápidas, gráfica con
///   «6 meses · 12 meses» y los grupos Por cobrar, Por pagar y Cuentas con su título fuera de la tarjeta.
/// - iPad: `iPadInicio` / `iPadInicioV` / `iPadInicioOscuro`, en maestro-detalle: columna con Efectivo, Resultados,
///   Por cobrar y Por pagar (la elegida rellena de Tinta) y, al lado, su detalle.
/// - Mac: `MacInicio`: cajas de cifras, gráfica de 12 meses con las cuentas al lado y las tablas de por cobrar y por
///   pagar; a la derecha, el inspector con la factura por cobrar elegida en la tabla (la primera si no hay otra).
/// - Primera vez: `EstadoVacio` (en todas, centrado y con ancho de lectura en iPad y Mac), con los primeros pasos.
///   Cuando ya hay movimientos y quedan pasos por hacer, una tarjeta «Primeros pasos» con los pendientes (se puede
///   ocultar en cada aparato).
struct HomeView: View {
    @ActiveCompanyQuery private var companies: [Company]
    /// Todas las empresas, para el selector del «Empresa · Mes ▾».
    @Query private var selectorCompanies: [Company]
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @CompanyQuery private var journalLines: [JournalLine]
    @CompanyQuery(sort: \Invoice.dueDate) private var invoices: [Invoice]
    @CompanyQuery(sort: \Bill.dueDate) private var bills: [Bill]
    @CompanyQuery private var expenses: [Expense]
    @CompanyQuery private var customers: [Customer]
    /// 1.4: la agenda («Hoy»).
    @CompanyQuery(sort: \Appointment.start) private var appointments: [Appointment]
    @CompanyQuery private var taxSettings: [EstimatedTaxSetting]
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery private var payments: [PaymentReceived]
    /// Para decir en «Configura tu sales tax» qué impuesto cobran las facturas.
    @CompanyQuery private var taxRates: [TaxRate]
    @CompanyQuery private var taxGroups: [TaxGroup]
    /// Su periodo de declaración da la fecha límite del sales tax (por nombre, como en Impuestos).
    @CompanyQuery(sort: \TaxAgency.name) private var taxAgencies: [TaxAgency]
    /// La tarjeta de primeros pasos del tablero se ocultó en este aparato.
    @AppStorage("homeSetupStepsHidden") private var setupStepsHidden = false
    /// Tutorial de seguir (1.4): empieza aquí y lleva por las filas de «Primeros pasos».
    @Environment(Recorrido.self) private var recorrido: Recorrido?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if os(iOS)
    @LayoutSizeClass private var sizeClass
    #endif

    /// Mes mostrado: 0 el actual, −1 el anterior…
    #if DEBUG
    /// `-qa.mes anterior` (solo Debug): arranca en el mes anterior (capturas de la App Store a principios de mes).
    @State private var monthOffset = UserDefaults.standard.string(forKey: "qa.mes") == "anterior" ? -1 : 0
    #else
    @State private var monthOffset = 0
    #endif
    @State private var chartMonths = 6
    @State private var sheet: NewItem?
    /// «Pon el saldo de tu banco» › una de las tres formas: se abre al cerrarse esa hoja (canvas 1.5, `PasosBanco`).
    @State private var afterBankBalance: BankBalanceWaysView.Way?
    @State private var connectingBank = false
    @CompanyQuery(sort: \BankConnection.connectedAt) private var bankConnections: [BankConnection]
    /// «Mover dinero» del «+» (build 40, QA Hudson H03): traspaso, pago de la tarjeta, retiro o aportación del dueño.
    @State private var movingMoney: MoveMoneyShortcut?
    @State private var width: CGFloat = 0
    /// Sección elegida en la columna del iPad (`iPadInicio`).
    @State private var padSection: PadSection = .results
    /// Aviso de la campana cuyo documento se abre encima.
    @State private var openedNotice: Notice?
    @ScaledMetric(relativeTo: .footnote) private var legendDot: CGFloat = 8
    @ScaledMetric(relativeTo: .body) private var padColumnWidth: CGFloat = 340
    #if os(macOS)
    /// Factura por cobrar elegida en la tabla para el inspector (`MacInicio`); sin elegir, la primera.
    @State private var macInvoiceID: UUID?
    @State private var payingInvoice: Invoice?
    @State private var openedInvoice: Invoice?
    @State private var openedCustomer: Customer?
    #endif

    enum NewItem: String, Identifiable {
        case invoice, expense, customer, openingBalance
        /// 1.5: «Pon el saldo de tu banco» con sus tres formas (conectar, importar o a mano), y el importar.
        case bankBalance, importFile
        var id: String { rawValue }
    }

    enum PadSection: String, CaseIterable, Identifiable {
        case cash, results, receivables, payables
        /// 1.4: las citas de hoy (canvas `iPadInicio`); solo si la agenda se usa.
        case today
        /// 1.4: el apartado para impuestos estimados (canvas `iPadInicio`, «Impuestos»), salvo que esté apagado.
        case setAside
        var id: String { rawValue }
    }

    // MARK: Datos

    /// Lo caro de Inicio, una vez por evaluación de `body` (`HomeComputations`).
    @State private var computed = HomeComputations()

    private var ledger: Ledger {
        if let ledger = computed.ledger { return ledger }
        let ledger = Ledger(accounts: accounts, lines: journalLines)
        computed.ledger = ledger
        return ledger
    }
    private var month: DateInterval { .month(containing: .now, offset: monthOffset) }
    private var thisMonth: IncomeStatement { statement(month) }
    private var lastMonth: IncomeStatement { statement(.month(containing: .now, offset: monthOffset - 1)) }

    private func statement(_ interval: DateInterval) -> IncomeStatement {
        if let statement = computed.statements[interval] { return statement }
        let statement = ledger.incomeStatement(interval)
        computed.statements[interval] = statement
        return statement
    }
    private var openInvoices: [Invoice] { invoices.filter { $0.isOpen && $0.balanceDue > 0 } }
    private var overdue: [Invoice] { openInvoices.filter { $0.daysOverdue() != nil } }
    // Los totales de Inicio no desbordan con importes imposibles ya guardados (revisión del 9-dic).
    private var overdueTotal: Int64 { overdue.reduce(Int64(0)) { $0.saturatingAdding($1.balanceDue) } }
    private var receivableTotal: Int64 { openInvoices.reduce(Int64(0)) { $0.saturatingAdding($1.balanceDue) } }
    /// Las vencidas primero (las más atrasadas arriba) y después por vencimiento.
    private var receivableRows: [Invoice] {
        openInvoices.sorted { ($0.daysOverdue() ?? -1, $1.dueDate) > ($1.daysOverdue() ?? -1, $0.dueDate) }
    }
    /// Por pagar en los próximos 14 días (también las ya vencidas).
    private var soonBills: [Bill] {
        let limit = Calendar.current.date(byAdding: .day, value: 14, to: .now) ?? .now
        return bills.filter { $0.isOpen && $0.balanceDue > 0 && $0.dueDate <= limit }
    }
    private var monthExpenses: Int64 { thisMonth.totalExpenses.saturatingAdding(thisMonth.totalCostOfGoodsSold) }
    private var previousExpenses: Int64 { lastMonth.totalExpenses.saturatingAdding(lastMonth.totalCostOfGoodsSold) }
    private var companyName: String { companies.first?.displayName ?? "" }

    /// Cuentas de Inicio: bancos y tarjetas siempre; caja y fondos no depositados si tienen saldo.
    private var shownAccounts: [Account] {
        ledger.moneyAccounts.filter { $0.subtype == .bank || $0.subtype == .creditCard || ledger.balance(of: $0) != 0 }
    }

    /// Cuentas que forman «Efectivo disponible» y ya tienen saldo o movimientos (banco, caja y tarjetas; sin los fondos
    /// no depositados). Con solo el banco del alta es 1: antes la tarjeta decía «3 cuentas» contando también el ahorro
    /// y la tarjeta vacíos de la plantilla (recorrido «cliente nuevo», 5-nov).
    private var cashAccounts: [Account] {
        // Las cuentas con alguna línea contabilizada: las del libro mayor (que ya solo tiene esas), sin volver a recorrer
        // todas las líneas con su asiento.
        let used = computed.usedAccountIDs ?? Set(ledger.lines.map(\.accountID))
        computed.usedAccountIDs = used
        return ledger.moneyAccounts.filter { $0.subtype != .undepositedFunds && (used.contains($0.id) || ledger.balance(of: $0) != 0) }
    }

    /// Primera vez (`EstadoVacio`): todavía no hay documentos ni más movimientos que los saldos de apertura del alta.
    private var isFirstUse: Bool {
        invoices.isEmpty && expenses.isEmpty && journalLines.allSatisfy { $0.entry?.source == .opening }
    }

    // MARK: Diseño

    private enum Layout { case phone, pad, mac }

    private var layout: Layout {
        #if os(macOS)
        return .mac
        #else
        // El maestro-detalle necesita la columna de 340 y al menos 420 para el detalle; con letra de accesibilidad
        // grande, el diseño del iPhone (una columna) no corta nada.
        if sizeClass == .compact || dynamicTypeSize >= .accessibility2 { return .phone }
        if width > 0 && width < padColumnWidth + 420 { return .phone }
        return .pad
        #endif
    }

    var body: some View {
        // Lo de la evaluación anterior no sirve: los datos pueden haber cambiado (por eso se evalúa otra vez).
        let _ = computed.reset()
        Group {
            if isFirstUse {
                RecorridoScrollView { firstUse }
            } else {
                switch layout {
                case .phone: RecorridoScrollView { phoneBody }
                case .pad: padBody
                case .mac: ScrollView { macBody }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Palette.background)
        // El tutorial de seguir va por las filas de «Primeros pasos»: si estaban ocultas, vuelven.
        .onChange(of: recorrido?.esGuiado ?? false, initial: true) { _, guiado in if guiado { setupStepsHidden = false } }
        .onAppear { recorrido?.empezarGuiadoSiHaceFalta() }
        .navigationTitle("Inicio")
        .headerTitle()
        #if os(macOS)
        .macInspectorToggle(isAvailable: !isFirstUse)
        #endif
        .toolbar { toolbar }
        .sheet(item: $sheet, onDismiss: openAfterBankBalance) { item in
            if item == .bankBalance {
                BankBalanceWaysView { way in
                    afterBankBalance = way
                    sheet = nil
                }
            } else {
                NavigationStack {
                    switch item {
                    case .invoice: InvoiceEditorView()
                    case .expense: ExpenseEditorView()
                    case .customer: CustomerEditorView()
                    case .openingBalance: OpeningBalanceSheet()
                    case .importFile: BankImportView(initialFile: nil)
                    case .bankBalance: EmptyView()
                    }
                }
                .editorSheetSizing()
            }
        }
        .sheet(isPresented: $connectingBank) { BankConnectFlow() }
        .sheet(item: $movingMoney) { shortcut in NavigationStack { JournalEntryEditorView(shortcut: shortcut) }.editorSheetSizing() }
        .navigationDestination(item: $openedNotice) { NoticeDestination(notice: $0) }
        #if DEBUG
        // `-qa.bancoPideEntrar 1` (solo Debug): el primer banco conectado pide volver a entrar (aviso de Inicio y campana).
        .task {
            guard UserDefaults.standard.bool(forKey: "qa.bancoPideEntrar") else { return }
            let books = Bookkeeper(context: modelContext)
            if let connection = try? books.bankConnections().first {
                try? books.markBankConnection(connection, status: .needsLogin, errorCode: "ITEM_LOGIN_REQUIRED")
            }
        }
        // `-qa.saldo 1` (solo Debug): abre «Pon el saldo de tu banco» de los primeros pasos (`-qa.saldo mano`, el de a mano).
        .task {
            guard let qa = UserDefaults.standard.string(forKey: "qa.saldo") else { return }
            try? await Task.sleep(for: .seconds(1))
            sheet = qa == "mano" ? .openingBalance : .bankBalance
        }
        #endif
        #if os(macOS)
        .macReportInspector(title: macInvoice.map(invoiceTitle) ?? String(localized: "Por cobrar"), hasSelection: macInvoice != nil,
                            placeholder: String(localized: "No tienes facturas pendientes de cobro."),
                            selectionKey: macInvoiceID?.uuidString, qaSelectRow: { index in
                                let rows = Array(receivableRows.prefix(8))
                                if rows.indices.contains(index) { macInvoiceID = rows[index].id }
                            }, isAvailable: !isFirstUse) {
            if let invoice = macInvoice { invoiceInspector(invoice) }
        } actions: {
            if let invoice = macInvoice { invoiceActions(invoice) }
        }
        .sheet(item: $payingInvoice) { invoice in NavigationStack { InvoicePaymentSheet(invoice: invoice) }.editorSheetSizing() }
        .navigationDestination(item: $openedInvoice) { InvoiceDetailView(invoice: $0) }
        .navigationDestination(item: $openedCustomer) { CustomerDetailView(customer: $0) }
        #endif
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        switch layout {
        case .phone:
            // Plan para contadores: de vuelta al panel de clientes (canvas `iPhoneEntrada`).
            #if os(iOS)
            if ClientsRouter.isAvailable(companies: selectorCompanies) {
                ToolbarItem(placement: .topBarLeading) {
                    // Icono y texto juntos (canvas «‹ Clientes»): con `Label` la barra deja solo el icono.
                    Button { ClientsRouter.shared.showPanel() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").fontWeight(.semibold)
                            Text(AppSection.clients.title)
                        }
                    }
                    .accessibilityLabel(Text("Volver a clientes"))
                }
            }
            #endif
            ToolbarItem(placement: .primaryAction) { bell }
            ToolbarItem(placement: .primaryAction) { newMenu }
            if let company = companies.first {
                ToolbarSpacer(.fixed, placement: .primaryAction)
                ToolbarItem(placement: .primaryAction) { companyButton(company) }
                    .sharedBackgroundVisibility(.hidden)
            }
        case .pad:
            ToolbarItem(placement: .primaryAction) { bell }
            ToolbarItem(placement: .primaryAction) { moveMoneyMenu }
            ToolbarItem(placement: .primaryAction) {
                Button { write(.expense) } label: { Label("Nuevo gasto", systemImage: "wallet.bifold") }.headerButton()
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                // Icono y texto juntos: con `Label` la barra del iPad deja solo el icono.
                Button { write(.invoice) } label: { HStack(spacing: 6) { Image(systemName: "plus"); Text("Factura") } }
                    .accessibilityLabel("Nueva factura")
                    .headerButton()
            }
        case .mac:
            ToolbarItem(placement: .primaryAction) { if !isFirstUse { periodMenu(compact: false) } }
            ToolbarItem(placement: .primaryAction) {
                ControlGroup {
                    Button { write(.expense) } label: { HStack(spacing: 4) { Image(systemName: "plus"); Text("Gasto") } }
                        .accessibilityLabel("Nuevo gasto")
                    Button { write(.invoice) } label: { HStack(spacing: 4) { Image(systemName: "plus"); Text("Factura") } }
                        .accessibilityLabel("Nueva factura")
                }
                .headerButton()
            }
            ToolbarItem(placement: .primaryAction) { moveMoneyMenu }
            ToolbarItem(placement: .primaryAction) { bell }
        }
    }

    /// iPad y Mac: «Mover dinero» junto a Gasto y Factura (en el iPhone va dentro del «+»).
    private var moveMoneyMenu: some View {
        Menu {
            MoveMoneyMenuItems { movingMoney = $0 }
        } label: {
            Label("Mover dinero", systemImage: "arrow.left.arrow.right")
        }
        .help("Mover dinero")
        .headerButton()
    }

    /// Abre un editor de la barra; en solo lectura, la pantalla de suscripción (QA del 10-nov: aquí se saltaba).
    private func write(_ item: NewItem) {
        SubscriptionStore.shared.whenWritable { sheet = item }
    }

    /// Al cerrarse «Pon el saldo de tu banco», la forma elegida.
    private func openAfterBankBalance() {
        guard let way = afterBankBalance else { return }
        afterBankBalance = nil
        switch way {
        case .connect: connectingBank = true
        case .importFile: sheet = .importFile
        case .manual: sheet = .openingBalance
        }
    }

    /// Campana de avisos (canvas `Home`, `iPadInicio`), junto a «+» en el mismo grupo de vidrio.
    private var bell: some View {
        NoticesButton(ledgerSize: journalLines.count) { openedNotice = $0 }.headerButton()
    }

    private var newMenu: some View {
        Menu {
            Button("Factura", systemImage: "doc.badge.plus") { write(.invoice) }
            Button("Gasto", systemImage: "wallet.bifold") { write(.expense) }
            Button("Cliente", systemImage: "person.badge.plus") { write(.customer) }
            Section("Mover dinero") {
                MoveMoneyMenuItems { movingMoney = $0 }
            }
        } label: { Label("Nuevo", systemImage: "plus").labelStyle(.iconOnly) }
        .headerButton()
    }

    /// Monograma de la empresa (canvas: el de la cuenta), que abre los ajustes.
    private func companyButton(_ company: Company) -> some View {
        NavigationLink { SettingsView() } label: {
            Text(Initials.from(company.name))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Palette.monogram, in: Circle())
        }
        .accessibilityLabel(String(localized: "Ajustes de \(companyName)"))
    }

    // MARK: Periodo

    /// «Octubre 2026 ▾»: elige el mes de las cifras (los últimos 12). Con la empresa delante («Ríos Diseño & Obra ·
    /// Octubre 2026 ▾», iPhone y columna del iPad) es también el selector de empresa (canvas `Home`): las empresas,
    /// «Añadir empresa…» y «Empresas…», y debajo los meses.
    private func periodMenu(compact: Bool, prefix: String? = nil) -> some View {
        Menu {
            if prefix != nil { CompanyMenuItems(companies: selectorCompanies) }
            Section {
                Picker("Mes", selection: $monthOffset) {
                    ForEach(0..<12, id: \.self) { offset in
                        Text(DateInterval.month(containing: .now, offset: -offset).start.monthYear).tag(-offset)
                    }
                }
                .pickerStyle(.inline)
            } header: {
                if prefix != nil { Text("Mes") }
            }
        } label: {
            HStack(spacing: 4) {
                Text([prefix, month.start.monthYear].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .font(compact ? .subheadline : .body)
            .foregroundStyle(compact ? Palette.ink2 : Palette.ink)
            .frame(minHeight: compact ? Metrics.target : nil)
            .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel(prefix == nil ? Text("Periodo") : Text("Empresa y periodo"))
        .accessibilityValue([prefix, month.start.monthYear].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// «Taller Uno ▾» de la primera vez (sin cifras no hay mes que elegir): solo el selector de empresa. Así una empresa
    /// recién creada también deja volver a las demás desde Inicio.
    private var companyMenu: some View {
        Menu {
            CompanyMenuItems(companies: selectorCompanies)
        } label: {
            HStack(spacing: 4) {
                Text(companyName).multilineTextAlignment(.leading)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .font(.subheadline)
            .foregroundStyle(Palette.ink2)
            .frame(minHeight: Metrics.target)
            .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel(Text("Empresa"))
        .accessibilityValue(companyName)
    }

    // MARK: Cifras

    /// «▲ 12%» (verde si es favorable); `suffix` añade « vs. sep». `nil` si el mes anterior es cero.
    private func change(_ current: Int64, _ previous: Int64, higherIsBetter: Bool, monthStyle: MonthStyle? = nil) -> (text: String, color: Color)? {
        guard previous != 0 else { return nil }
        // En 128 bits, y sin llegar a `Int64.min` (que `abs` no admite): con importes imposibles ya guardados no
        // desborda (revisión del 9-dic). Con cifras normales, la misma división de siempre.
        let wide = (Int128(current) - Int128(previous)) * 100 / Int128(previous.magnitude)
        let percent = Int64(Swift.min(Swift.max(wide, -Int128(Int64.max)), Int128(Int64.max)))
        let good = higherIsBetter ? percent >= 0 : percent <= 0
        let arrow = percent >= 0 ? "▲" : "▼"
        let text: String
        if let monthStyle {
            let previousMonth = DateInterval.month(containing: .now, offset: monthOffset - 1).start
            let name = monthStyle == .short ? previousMonth.shortMonth : previousMonth.formatted(.appDateTime.month(.wide))
            text = String(localized: "\(arrow) \(abs(percent))% vs. \(name)")
        } else {
            text = "\(arrow) \(abs(percent))%"
        }
        return (text, good ? Palette.positive : Palette.negative)
    }

    private enum MonthStyle { case short, long }

    /// La ganancia en el color de la marca; la pérdida, en rojo.
    private var profitColor: Color { thisMonth.netIncome < 0 ? Palette.negative : Palette.brand }

    private var margin: String? {
        thisMonth.totalIncome > 0 ? String(localized: "Margen \(thisMonth.netIncome * 100 / thisMonth.totalIncome)%") : nil
    }

    /// «Cuenta corriente · según libros» con una sola cuenta; «2 cuentas · según libros»; sin movimientos, dicho.
    private var accountsDetail: String { accountsSummary(short: false) }

    /// `short`: sin «· según libros» (fila de la columna del iPad).
    private func accountsSummary(short: Bool) -> String {
        let used = cashAccounts
        if used.isEmpty { return String(localized: "Sin movimientos todavía") }
        if used.count == 1, let only = used.first {
            return short ? only.maskedName : String(localized: "\(only.maskedName) · según libros")
        }
        if short { return String(localized: "\(used.count) cuentas") }
        // Las tarjetas restan: decirlo, porque el flujo de efectivo da otra cifra (sin restarlas) y parecían dos
        // «efectivos» distintos (QA Hudson, H18).
        let cardDebt = used.filter { $0.subtype == .creditCard }.reduce(Int64(0)) { $0.saturatingAdding(ledger.balance(of: $1)) }
        return cardDebt > 0
            ? String(localized: "\(used.count) cuentas · menos \(cardDebt.money) de tarjetas · según libros")
            : String(localized: "\(used.count) cuentas · según libros")
    }

    /// Ingresos · Gastos · Ganancia en tres columnas (`Home`: dentro de la tarjeta de efectivo; `iPadInicio`: en su
    /// propia tarjeta, con separadores verticales). Con letra de accesibilidad, una debajo de otra.
    private func resultColumns(large: Bool) -> some View {
        let income = change(thisMonth.totalIncome, lastMonth.totalIncome, higherIsBetter: true, monthStyle: large ? .short : nil)
        let spent = change(monthExpenses, previousExpenses, higherIsBetter: false, monthStyle: large ? .short : nil)
        // Cada cifra con su color (decisión del usuario, 16-nov, tras un test de usuario que no encontraba la ganancia):
        // ingresos en verde, gastos en rojo y la ganancia en el color de la marca (en rojo si es pérdida).
        let items: [(String, Int64, String?, Color, Color)] = [
            (String(localized: "Ingresos"), thisMonth.totalIncome, income?.text, income?.color ?? Palette.ink2, Palette.income),
            (String(localized: "Gastos"), monthExpenses, spent?.text, spent?.color ?? Palette.ink2, Palette.expense),
            (large ? String(localized: "Ganancia neta") : String(localized: "Ganancia del mes"), thisMonth.netIncome, margin,
             Palette.ink2, profitColor),
        ]
        let stacked = dynamicTypeSize.isAccessibilitySize
        let stack = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: large ? 16 : 8))
        return stack {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(spacing: large ? 16 : 0) {
                    if large && index > 0 && !stacked {
                        Rectangle().fill(Palette.separator).frame(width: 0.5).frame(maxHeight: .infinity)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.0).font(large ? .subheadline : .footnote).foregroundStyle(Palette.ink2)
                        Text(large ? item.1.money : item.1.moneyWhole)
                            .font(large ? .amount(24) : .headline).monospacedDigit()
                            .foregroundStyle(item.4).lineLimit(1).minimumScaleFactor(0.6)
                        if let note = item.2 {
                            Text(note).font(.footnote).foregroundStyle(item.3).lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.0)
                    .accessibilityValue([item.1.money, item.2.map(KPITile.spoken)].compactMap { $0 }.joined(separator: ", "))
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// «Efectivo disponible» con la cifra grande y «● N cuentas · según libros».
    private func cashHeader(amountSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Efectivo disponible").font(.subheadline).foregroundStyle(Palette.ink2)
            Text(ledger.availableCash.money).font(.amount(amountSize)).foregroundStyle(Palette.ink)
                .lineLimit(1).minimumScaleFactor(0.5)
            HStack(spacing: 6) {
                StatusDot(color: Palette.green)
                Text(accountsDetail)
            }
            .font(.footnote).foregroundStyle(Palette.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: - iPhone (`Home`)

    private var phoneBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            periodMenu(compact: true, prefix: companyName)
                .recorridoObjetivo("home.period").id("home.period")
                .padding(.horizontal, Metrics.gutter)

            // Mientras los libros son los de ejemplo: «Empezar con mi empresa».
            SampleBooksBanner()
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 8)

            if let lock = companies.first?.lockDate {
                ClosedBooksLine(lockDate: lock).padding(.horizontal, Metrics.gutter)
            }

            // 1.5: un banco conectado pide volver a entrar (canvas `InicioAviso`).
            BankLoginHomeCard()

            VStack(alignment: .leading, spacing: 14) {
                cashHeader(amountSize: 36)
                Rectangle().fill(Palette.separator).frame(height: 0.5)
                resultColumns(large: false)
            }
            .padding(18)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .recorridoObjetivo("home.summary")
            .id("home.summary")
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 8)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Resumen del mes")

            if showsSetupCard {
                setupCard
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.top, 20)
            }

            quickActions
                .recorridoObjetivo("home.quick")
                .id("home.quick")
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 20)

            // 1.4: las citas de hoy (canvas `Main`), solo si la agenda se usa.
            TodayAppointmentsCard()
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 16)

            if showsSalesTax {
                group(String(localized: "Impuestos"), recorrido: "home.salesTax") { salesTaxCard }
            }

            group(String(localized: "Ingresos y gastos"), recorrido: "home.chart") {
                chartCard(height: dynamicTypeSize.isAccessibilitySize ? 220 : 150, barWidth: chartMonths == 6 ? 15 : 8,
                          pickerOnTop: true)
            }

            // 1.4: apartado para impuestos estimados (canvas `Main`), salvo que esté apagado.
            if EstimatedTaxCard.isShown(settings: taxSettings, company: companies.first) {
                group(String(localized: "Apartado para impuestos"), recorrido: "home.setAside") { EstimatedTaxCard() }
            }

            group(String(localized: "Por cobrar"), recorrido: "home.receivables") {
                receivablesCard(limit: 3)
            } trailing: { seeAllInvoices }

            group(String(localized: "Por pagar · 14 días"), recorrido: "home.payables") {
                payablesCard
            } trailing: { seeAllBills }

            group(String(localized: "Cuentas"), recorrido: "home.accounts") {
                accountsCard
            } trailing: { bankingLink }
        }
        .padding(.bottom, 24)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
    }

    /// Grupo de Inicio: título fuera de la tarjeta (`SectionHeader`, a 32 pt del borde como en el canvas) y la tarjeta.
    /// El recorrido ilumina los dos juntos: si solo iluminaba la tarjeta, en pantallas pequeñas (iPhone 13 mini) su
    /// globo quedaba encima y tapaba el título («Taxes», «Receivables · See all»; tester de Beta Family, 20-nov).
    private func group(_ title: String, recorrido: String, @ViewBuilder content: () -> some View,
                       @ViewBuilder trailing: () -> some View = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: title, trailing: trailing)
                .padding(.bottom, 8)
            content()
        }
        .recorridoObjetivo(recorrido).id(recorrido)
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 26)
    }

    private var seeAllInvoices: some View {
        SectionLink(item: .sales(.invoices)) { SalesView(fixedSegment: .invoices) } label: { Text("Ver todo") }
            .buttonStyle(.plain).foregroundStyle(Palette.brand)
    }

    private var seeAllBills: some View {
        SectionLink(item: .expenses(.bills)) { ExpensesView(fixedSegment: .bills) } label: { Text("Ver todo") }
            .buttonStyle(.plain).foregroundStyle(Palette.brand)
    }

    /// Banca 1.2: con movimientos por revisar, «Revisar N» lleva a la bandeja (canvas `MacInicio`).
    private var bankingLink: some View {
        BankingHomeLink()
    }

    /// Factura · Gasto · Cliente («Escanear» es de la fase 2). Con letra de accesibilidad, una fila por acción.
    @ViewBuilder
    private var quickActions: some View {
        let actions: [(String, String, NewItem)] = [
            (String(localized: "Factura"), "doc.badge.plus", .invoice),
            (String(localized: "Gasto"), "wallet.bifold", .expense),
            (String(localized: "Cliente"), "person.badge.plus", .customer),
        ]
        if dynamicTypeSize.isAccessibilitySize {
            RowGroup(dividerInset: 16 + 30 + 12) {
                ForEach(actions, id: \.2) { action in
                    Button { sheet = action.2 } label: {
                        HomeRow(title: action.0, chevron: false) {
                            IconTile(systemImage: action.1, foreground: Palette.brand)
                        }
                    }
                    .buttonStyle(.plain)
                    .recorridoObjetivo("home.rapido.\(action.2.rawValue)").id("home.rapido.\(action.2.rawValue)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Acciones rápidas")
        } else {
            HStack(alignment: .top, spacing: 8) {
                ForEach(actions, id: \.2) { action in
                    QuickAction(title: action.0, systemImage: action.1) { sheet = action.2 }
                        // Tutorial de seguir repetido desde Ayuda: sin la fila de «Primeros pasos», se toca esto.
                        .recorridoObjetivo("home.rapido.\(action.2.rawValue)").id("home.rapido.\(action.2.rawValue)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Acciones rápidas")
        }
    }

    // MARK: Gráfica

    private struct MonthPoint: Identifiable {
        let month: Date
        let isIncome: Bool
        let amount: Double
        var id: String { "\(month.timeIntervalSince1970)-\(isIncome)" }
        /// Categoría del eje: el mes («2026-11»).
        var key: String { month.formatted(.iso8601.year().month()) }
    }

    private func chartPoints(months: Int) -> [MonthPoint] {
        (0..<months).reversed().flatMap { back -> [MonthPoint] in
            let interval = DateInterval.month(containing: .now, offset: monthOffset - back)
            let result = statement(interval)
            return [
                MonthPoint(month: interval.start, isIncome: true, amount: Money(minorUnits: result.totalIncome).decimalValue.doubleValue),
                MonthPoint(month: interval.start, isIncome: false,
                           amount: Money(minorUnits: result.totalExpenses.saturatingAdding(result.totalCostOfGoodsSold)).decimalValue.doubleValue),
            ]
        }
    }

    /// Resumen hablado: ingresos y gastos de cada mes.
    private func chartSummary(_ points: [MonthPoint]) -> String {
        Dictionary(grouping: points, by: \.month).sorted { $0.key < $1.key }.map { month, points in
            let income = (points.first { $0.isIncome }?.amount ?? 0).formatted(.currency(code: "USD"))
            let spent = (points.first { !$0.isIncome }?.amount ?? 0).formatted(.currency(code: "USD"))
            let name = month.formatted(.appDateTime.month(.wide))
            return String(localized: "\(name): ingresos \(income), gastos \(spent)")
        }
        .joined(separator: ". ")
    }

    /// Barras Tinta (ingresos) y naranja (gastos), guías en «$10k» a la derecha y leyenda con puntos. En el iPhone el
    /// segmentado va arriba (`Home`); en el iPad, con la leyenda en la misma fila (`iPadInicio`).
    private func chartCard(height: CGFloat, barWidth: CGFloat, pickerOnTop: Bool, months fixedMonths: Int? = nil,
                           title: String? = nil) -> some View {
        let months = fixedMonths ?? chartMonths
        let points = chartPoints(months: months)
        return VStack(alignment: .leading, spacing: 14) {
            if let title {
                ViewThatFits(in: .horizontal) {
                    HStack { Text(title).font(.cardTitle).fixedSize(); Spacer(minLength: 12); legend }
                    VStack(alignment: .leading, spacing: 6) { Text(title).font(.cardTitle); legend }
                }
            } else if pickerOnTop {
                monthsPicker
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack { legend.fixedSize(); Spacer(minLength: 12); monthsPicker.fixedSize() }
                    VStack(alignment: .leading, spacing: 10) { legend; monthsPicker }
                }
            }
            // Meses como categorías («2026-11»), no como fechas: con fechas y `.position(by:)` el par de barras quedaba
            // corrido medio mes respecto a su letra, y el último se montaba sobre el eje (QA del 10-nov).
            Chart(points) { point in
                // Desde cero cada una (`yStart`/`yEnd`): con el mismo mes, `y:` las apilaba.
                BarMark(x: .value("Mes", point.key), yStart: .value("Importe", 0), yEnd: .value("Importe", point.amount),
                        width: .fixed(barWidth))
                    .foregroundStyle(by: .value("Serie", point.isIncome ? String(localized: "Ingresos") : String(localized: "Gastos")))
                    // El par junto y centrado en su mes: cada barra media barra a un lado. Con `.position(by:)` se
                    // repartían por todo el ancho del mes y parecían del mes de al lado.
                    .offset(x: point.isIncome ? -(barWidth / 2 + 1) : barWidth / 2 + 1)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3))
            }
            .chartForegroundStyleScale([String(localized: "Ingresos"): Palette.income, String(localized: "Gastos"): Palette.expense])
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks(values: points.filter(\.isIncome).map(\.key)) { value in
                    AxisValueLabel {
                        if let key = value.as(String.self), let month = points.first(where: { $0.key == key })?.month {
                            Text(month.formatted(.appDateTime.month(.narrow))).foregroundStyle(Palette.ink2)
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Palette.separator)
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            // «$10k» como el canvas; el formato compacto del sistema pone «$10 K».
                            Text(amount == 0 ? "$0" : "$\(Int((amount / 1000).rounded()))k").foregroundStyle(Palette.ink2)
                        }
                    }
                }
            }
            // Los ejes no crecen más allá de xxxLarge (se amontonaban); las cifras están en el resumen hablado.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(height: height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "Ingresos y gastos de los últimos \(months) meses"))
            .accessibilityValue(chartSummary(points))
            if pickerOnTop && title == nil { legend }
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 16)
        .homeCard()
    }

    private var monthsPicker: some View {
        FilterPicker(title: String(localized: "Periodo de la gráfica"), options: [6, 12], selection: $chartMonths) {
            $0 == 6 ? String(localized: "6 meses") : String(localized: "12 meses")
        }
    }

    private var legend: some View {
        HStack(spacing: 16) {
            legendItem(String(localized: "Ingresos"), Palette.income)
            legendItem(String(localized: "Gastos"), Palette.expense)
        }
        .font(.footnote)
        .foregroundStyle(Palette.ink2)
        .accessibilityHidden(true)
    }

    private func legendItem(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: legendDot, height: legendDot)
            Text(title)
        }
    }

    // MARK: Por cobrar

    /// Total pendiente, barra vencido (rojo) / por vencer (Tinta) y sus importes.
    private func receivablesSummary(amountSize: CGFloat, counts: Bool) -> some View {
        let upcoming = receivableTotal.saturatingSubtracting(overdueTotal)
        let overdueText = counts ? String(localized: "Vencido \(overdueTotal.money) · \(overdue.count) facturas")
            : String(localized: "Vencido \(overdueTotal.money)")
        let upcomingText = counts ? String(localized: "Por vencer \(upcoming.money) · \(openInvoices.count - overdue.count) facturas")
            : String(localized: "Por vencer \(upcoming.money)")
        return VStack(alignment: .leading, spacing: 10) {
            AdaptiveRow(alignment: .firstTextBaseline) {
                Text("Total pendiente").font(.subheadline).foregroundStyle(Palette.ink2)
            } trailing: {
                Text(receivableTotal.money).font(.amount(amountSize)).foregroundStyle(Palette.ink)
            }
            if receivableTotal > 0 {
                GeometryReader { proxy in
                    let overdueWidth = overdueTotal == 0 ? 0 : max(4, (proxy.size.width - 2) * CGFloat(overdueTotal) / CGFloat(receivableTotal))
                    HStack(spacing: overdueTotal > 0 && upcoming > 0 ? 2 : 0) {
                        if overdueTotal > 0 { Rectangle().fill(Palette.red).frame(width: overdueWidth) }
                        if upcoming > 0 { Rectangle().fill(Palette.brand) }
                    }
                }
                .frame(height: 6)
                .background(Palette.surface2)
                .clipShape(Capsule())
                .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(overdueText).foregroundStyle(overdueTotal > 0 ? Palette.negative : Palette.ink2).fixedSize()
                        Spacer(minLength: 8)
                        Text(upcomingText).foregroundStyle(Palette.ink2).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(overdueText).foregroundStyle(overdueTotal > 0 ? Palette.negative : Palette.ink2)
                        Text(upcomingText).foregroundStyle(Palette.ink2)
                    }
                }
                .font(.footnote)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// «F-1038 · venció el 23 oct» / «F-1047 · vence el 12 nov».
    private func dueText(_ invoice: Invoice) -> String {
        let date = invoice.dueDate.dayMonth
        return invoice.daysOverdue() != nil ? String(localized: "\(invoice.number) · venció el \(date)")
            : String(localized: "\(invoice.number) · vence el \(date)")
    }

    private func invoiceRow(_ invoice: Invoice) -> some View {
        let status = StatusChip(invoice: invoice)
        return NavigationLink { InvoiceDetailView(invoice: invoice) } label: {
            HomeRow(title: invoice.customer?.name ?? String(localized: "Sin cliente"), subtitle: dueText(invoice)) {
                EmptyView()
            } trailing: {
                VStack(alignment: dynamicTypeSize.amountAlignment, spacing: 1) {
                    Text(invoice.balanceDue.money).monospacedDigit().foregroundStyle(Palette.ink)
                    Text(status.text).font(.footnote).foregroundStyle(status.foreground)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func receivablesCard(limit: Int) -> some View {
        VStack(spacing: 0) {
            receivablesSummary(amountSize: 22, counts: false)
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)
            if openInvoices.isEmpty {
                Divider().padding(.leading, 16)
                emptyRow(String(localized: "No tienes facturas pendientes de cobro."))
            }
            ForEach(receivableRows.prefix(limit)) { invoice in
                Divider().padding(.leading, 16)
                invoiceRow(invoice)
            }
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Palette.ink2)
            .frame(maxWidth: .infinity, minHeight: Metrics.target, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 8)
    }

    // MARK: Sales tax

    /// Saldo de «Sales tax por pagar» según libros (el mismo que en Impuestos › Resumen).
    private var salesTaxPayable: Int64 {
        let ledger = self.ledger
        return accounts.filter { $0.subtype == .salesTaxPayable }.reduce(Int64(0)) { $0.saturatingAdding(ledger.balance(of: $1)) }
    }

    /// El sales tax a la vista en Inicio (build 7: Iván, «el resumen del sales tax debería salir en la página de inicio,
    /// no escondido en Más»), salvo en una empresa que no cobra ninguno ni debe nada (estados sin sales tax).
    private var showsSalesTax: Bool { companies.first?.defaultTaxGroupID != nil || salesTaxPayable != 0 }

    /// Fecha límite del periodo actual (mes, trimestre o año de la agencia): el día 20 del mes siguiente, la misma que
    /// Impuestos › Resumen (Eric, Beta Family, build 55: antes era siempre la del trimestre).
    private var salesTaxDueDate: Date {
        SalesTaxShownPeriod(.shownForSalesTax(taxAgencies)).deadline
    }

    /// «Austin, TX · 8.25%»: lo que cobran las facturas nuevas.
    private var defaultTaxLabel: String? {
        guard let id = companies.first?.defaultTaxGroupID else { return nil }
        if let group = taxGroups.first(where: { $0.id == id }) {
            return "\(group.name) · \(StateTaxNote.percent(group.combinedRateMillionths))"
        }
        if let rate = taxRates.first(where: { $0.id == id }) { return "\(rate.name) · \(StateTaxNote.percent(rate.rateMillionths))" }
        return nil
    }

    /// Una fila: cuánto se debe (o «al día»), cuándo se declara y, al tocarla, Impuestos › Resumen.
    private var salesTaxRow: some View {
        let position = SalesTaxPosition(liabilityBalance: salesTaxPayable)
        let subtitle: String = switch position {
        // Cortos: la fila es de una línea (con «Declarar y pagar antes del…» se cortaba en el iPhone).
        case .owed: String(localized: "Vence el \(salesTaxDueDate.dayMonth)")
        case .settled: defaultTaxLabel ?? String(localized: "No debes nada")
        case .credit: String(localized: "Se descuenta de la próxima declaración")
        }
        return SectionLink(item: .taxes(.salesTax)) { TaxesView() } label: {
            HomeRow(title: position.title, subtitle: subtitle) {
                IconTile(systemImage: "percent", foreground: Palette.red)
            } trailing: {
                Text(position.amount.money).fontWeight(.semibold).monospacedDigit().foregroundStyle(Palette.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Abre Impuestos"))
    }

    /// La fila del sales tax como tarjeta (iPhone y Mac).
    private var salesTaxCard: some View {
        salesTaxRow
            .homeCard()
    }

    // MARK: Por pagar

    private func billRow(_ bill: Bill) -> some View {
        let vendor = bill.vendor?.name ?? String(localized: "Proveedor")
        let subtitle = bill.vendorNumber.isEmpty ? String(localized: "Factura por pagar")
            : String(localized: "Factura por pagar \(bill.vendorNumber)")
        return HomeRow(title: vendor, subtitle: subtitle, chevron: false) {
            DateTile(date: bill.dueDate)
        } trailing: {
            Text(bill.balanceDue.money).monospacedDigit().foregroundStyle(Palette.ink)
        }
        .accessibilityLabel(String(localized: "\(vendor), vence el \(bill.dueDate.dayMonth)"))
    }

    private var payablesCard: some View {
        RowGroup(dividerInset: 16 + 38 + 12) {
            if soonBills.isEmpty {
                emptyRow(String(localized: "Nada por pagar en las próximas dos semanas."))
            }
            ForEach(soonBills) { billRow($0) }
        }
    }

    // MARK: Cuentas

    private func accountTile(_ account: Account) -> IconTile {
        switch account.subtype {
        case .creditCard: IconTile(systemImage: "creditcard", foreground: Palette.creditCard)
        case .cash: IconTile(systemImage: "banknote", foreground: Palette.green)
        case .undepositedFunds: IconTile(systemImage: "tray.and.arrow.down", foreground: Palette.teal)
        default: IconTile(systemImage: "building.columns", foreground: Palette.bankAccount)
        }
    }

    private func accountRow(_ account: Account) -> some View {
        NavigationLink { LedgerView(account: account) } label: {
            HomeRow(title: account.maskedName, subtitle: "\(account.code) · \(account.subtype.title)") {
                accountTile(account)
            } trailing: {
                Text(ledger.cashBalance(of: account).money).monospacedDigit().foregroundStyle(Palette.ink)
            }
        }
        .buttonStyle(.plain)
    }

    private var accountsCard: some View {
        RowGroup(dividerInset: 16 + 30 + 12) {
            if shownAccounts.isEmpty { emptyRow(String(localized: "Aún no tienes cuentas de banco ni tarjetas.")) }
            ForEach(shownAccounts) { accountRow($0) }
        }
    }

    // MARK: - iPad (`iPadInicio`)

    private var padBody: some View {
        VStack(spacing: 0) {
            // Mientras los libros son los de ejemplo, a todo el ancho encima de la columna y el detalle.
            SampleBooksBanner()
                .padding(.leading, 8).padding(.trailing, 24).padding(.bottom, 12)
            if let lock = companies.first?.lockDate {
                ClosedBooksLine(lockDate: lock)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 8).padding(.bottom, 4)
            }
            HStack(alignment: .top, spacing: 0) {
                padColumn
                    .frame(width: padColumnWidth)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) { padDetail }
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                        .padding(.bottom, 32)
                        .frame(maxWidth: 900, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(padSection)
            }
        }
    }

    private func padTitle(_ section: PadSection) -> String {
        switch section {
        case .cash: String(localized: "Efectivo")
        case .results: String(localized: "Resultados")
        case .receivables: String(localized: "Por cobrar")
        case .payables: String(localized: "Por pagar")
        case .today: String(localized: "Hoy")
        case .setAside: String(localized: "Apartado para impuestos")
        }
    }

    @ReportBasisSetting private var reportBasis

    private var setAside: EstimatedTaxSummary? {
        if let setAside = computed.setAside { return setAside }
        _ = journalLines.count
        let setAside = try? Bookkeeper(context: modelContext).estimatedTaxSummary(basis: reportBasis)
        computed.setAside = .some(setAside)
        return setAside
    }

    private var today: TodayAppointments {
        if let today = computed.today { return today }
        let today = TodayAppointments(context: modelContext, stored: appointments)
        computed.today = today
        return today
    }

    /// Las secciones de la columna; «Hoy» solo si la agenda se usa.
    private var padSections: [PadSection] {
        PadSection.allCases.filter {
            ($0 != .today || today.isUsed)
                && ($0 != .setAside || EstimatedTaxCard.isShown(settings: taxSettings, company: companies.first))
        }
    }

    /// Columna del resumen: empresa · mes, y las cuatro secciones con icono, detalle y cifra.
    private var padColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                periodMenu(compact: true, prefix: companyName)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                ForEach(padSections) { section in padItem(section) }
                if showsSalesTax {
                    Divider().padding(.horizontal, 12).padding(.vertical, 4)
                    // El icono alineado con el de las secciones (`padItem` tiene 12 de margen; `HomeRow`, 16).
                    salesTaxRow.padding(.leading, -4)
                }
                if showsSetupCard {
                    setupCard.padding(.top, 14)
                }
            }
            .padding(8)
        }
        .scrollBounceBehavior(.basedOnSize)
        // Radio de tarjeta: antes 26, el único así (repaso visual, build 56). Gris de las columnas maestro y no blanco,
        // como la tarjeta de las demás listas (`MasterCardPage`, pedido del usuario del 21-nov).
        .background(Palette.masterColumn, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .padding(.leading, 8).padding(.bottom, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Secciones del resumen")
        .recorridoObjetivo("pad.home.column")
    }

    private func padItem(_ section: PadSection) -> some View {
        let selected = padSection == section
        let soonTotal = soonBills.reduce(Int64(0)) { $0.saturatingAdding($1.balanceDue) }
        let (icon, color, subtitle, subtitleColor, value): (String, Color, String, Color, String) = switch section {
        case .cash:
            ("building.columns", Palette.blue, accountsSummary(short: true), Palette.ink2, ledger.availableCash.moneyWhole)
        case .results:
            ("chart.bar.xaxis", Palette.indigo, margin.map { String(localized: "Ganancia · \($0.lowercased())") } ?? String(localized: "Ganancia del mes"),
             Palette.ink2, thisMonth.netIncome.moneyWhole)
        case .receivables:
            ("doc.text", Palette.green,
             overdue.isEmpty ? String(localized: "\(openInvoices.count) facturas abiertas")
                : String(localized: "\(overdue.count) vencidas · \(overdueTotal.money)"),
             overdue.isEmpty ? Palette.ink2 : Palette.negative, receivableTotal.moneyWhole)
        case .payables:
            ("calendar", Palette.orange, String(localized: "Próximos 14 días"), Palette.ink2, soonTotal.moneyWhole)
        case .today:
            ("calendar.day.timeline.left", Palette.red, today.padSubtitle, Palette.ink2, "\(today.items.count)")
        case .setAside:
            ("building.columns.circle", Palette.indigo,
             setAside.map { String(localized: "Vence el \($0.focus.period.due.dayMonth)") } ?? "",
             Palette.ink2, (setAside?.focus.toSetAside ?? 0).moneyWhole)
        }
        return Button { padSection = section } label: {
            HStack(spacing: 12) {
                IconTile(systemImage: icon, foreground: color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(padTitle(section)).font(.body)
                    Text(subtitle).font(.footnote).foregroundStyle(selected ? Palette.onBrandFill.opacity(0.85) : subtitleColor)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(value).font(.body.weight(.semibold)).monospacedDigit()
            }
            .foregroundStyle(selected ? Palette.onBrandFill : Palette.ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 64)
            .background(selected ? Palette.brandFill : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        // Tutorial de seguir: en el iPad el apartado para impuestos es esta fila (en el iPhone y el Mac, la tarjeta).
        .recorridoObjetivo("pad.apartado", si: section == .setAside)
    }

    @ViewBuilder
    private var padDetail: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(padTitle(padSection)).font(.largeTitle.weight(.bold)).foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text(padLede).font(.subheadline).foregroundStyle(Palette.ink2)
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 16)

        VStack(alignment: .leading, spacing: 20) {
            switch padSection {
            case .cash:
                cashHeader(amountSize: 34)
                    .padding(.horizontal, 20).padding(.vertical, 18)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: String(localized: "Cuentas")) { bankingLink }
                    accountsCard
                }
            case .results:
                resultColumns(large: true)
                    .padding(.horizontal, 20).padding(.vertical, 18)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                chartCard(height: 220, barWidth: chartMonths == 6 ? 18 : 9, pickerOnTop: false)
                SectionLink(item: .report(.income)) { ReportsView(fixedKind: .income) } label: { Text("Ver estado de resultados") }
                    .buttonStyle(FillCapsuleButtonStyle(fullWidth: false))
            case .receivables:
                receivablesSummary(amountSize: 28, counts: true)
                    .padding(.horizontal, 20).padding(.vertical, 16)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                RowGroup(dividerInset: 16) {
                    if openInvoices.isEmpty { emptyRow(String(localized: "No tienes facturas pendientes de cobro.")) }
                    ForEach(receivableRows.prefix(8)) { invoiceRow($0) }
                }
                SectionLink(item: .sales(.invoices)) { SalesView(fixedSegment: .invoices) } label: { Text("Ver todas las facturas") }
                    .buttonStyle(FillCapsuleButtonStyle(fullWidth: false))
            case .payables:
                payablesCard
                SectionLink(item: .expenses(.bills)) { ExpensesView(fixedSegment: .bills) } label: { Text("Ver todas las facturas por pagar") }
                    .buttonStyle(FillCapsuleButtonStyle(fullWidth: false))
            case .setAside:
                if let setAside {
                    EstimatedTaxSummaryContent(summary: setAside)
                        .padding(.horizontal, 20).padding(.vertical, 18)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                        .recorridoObjetivo("pad.apartado.detalle")
                }
                SectionLink(item: .taxes(.estimated)) { EstimatedTaxView() } label: { Text("Ver impuestos estimados") }
                    .buttonStyle(FillCapsuleButtonStyle(fullWidth: false))
            case .today:
                RowGroup {
                    if today.items.isEmpty { emptyRow(String(localized: "Sin citas hoy")) }
                    ForEach(today.items) { AppointmentLinkRow(occurrence: $0, customers: customers) }
                }
                SectionLink(item: .section(.agenda)) { AgendaView() } label: { Text("Ver la agenda") }
                    .buttonStyle(FillCapsuleButtonStyle(fullWidth: false))
            }
        }
    }

    private var padLede: String {
        switch padSection {
        case .cash: accountsDetail
        case .results: String(localized: "\(month.start.monthYear) · ingresos, gastos y ganancia")
        case .receivables: String(localized: "\(openInvoices.count) facturas abiertas")
        case .payables: String(localized: "Próximos 14 días · \(soonBills.reduce(Int64(0)) { $0.saturatingAdding($1.balanceDue) }.money)")
        case .today: Date.now.formatted(.appDateTime.weekday(.wide).day().month(.wide)).sentenceCased + " · " + today.padSubtitle
        case .setAside: setAside.map { "\($0.focus.period.title) · " + String(localized: "\($0.percent) % de la ganancia") } ?? ""
        }
    }

    // MARK: - Mac (`MacInicio`)

    private var macKPIs: [KPIItem] {
        let income = change(thisMonth.totalIncome, lastMonth.totalIncome, higherIsBetter: true, monthStyle: .long)
        let spent = change(monthExpenses, previousExpenses, higherIsBetter: false, monthStyle: .long)
        return [
            KPIItem(title: String(localized: "Efectivo disponible"), value: ledger.availableCash.money, foot: accountsDetail),
            KPIItem(title: String(localized: "Ingresos del mes"), value: thisMonth.totalIncome.money, foot: income?.text, footColor: income?.color ?? Palette.ink2,
                    valueColor: Palette.income),
            KPIItem(title: String(localized: "Gastos del mes"), value: monthExpenses.money, foot: spent?.text, footColor: spent?.color ?? Palette.ink2,
                    valueColor: Palette.expense),
            KPIItem(title: String(localized: "Ganancia neta"), value: thisMonth.netIncome.money, foot: margin, valueColor: profitColor),
        ]
    }

    private var macBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Text(companyName).font(.subheadline).foregroundStyle(Palette.ink2)
                if let lock = companies.first?.lockDate { ClosedBooksLine(lockDate: lock) }
            }
            // Mientras los libros son los de ejemplo: «Empezar con mi empresa».
            SampleBooksBanner()
            if showsSetupCard { setupCard.frame(maxWidth: 760, alignment: .leading) }
            KPIGrid(items: macKPIs, large: true)
            if showsSalesTax { salesTaxCard.frame(maxWidth: 760, alignment: .leading) }
            // 1.4: las citas de hoy y el apartado para impuestos, uno al lado del otro si caben (solo lo que se usa).
            let showsSetAside = EstimatedTaxCard.isShown(settings: taxSettings, company: companies.first)
            if today.isUsed && showsSetAside {
                macPair(firstShare: 1) { TodayAppointmentsCard() } and: { EstimatedTaxCard(showsTitle: true) }
            } else if today.isUsed {
                TodayAppointmentsCard().frame(maxWidth: 760, alignment: .leading)
            } else if showsSetAside {
                EstimatedTaxCard(showsTitle: true).frame(maxWidth: 760, alignment: .leading)
            }
            macPair(firstShare: 2) {
                chartCard(height: 190, barWidth: 12, pickerOnTop: false, months: 12,
                          title: String(localized: "Ingresos y gastos · 12 meses"))
            } and: {
                macAccounts
            }
            macPair(firstShare: 1) { macReceivables } and: { macPayables }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.top, 8).padding(.bottom, 28)
    }

    /// Dos bloques lado a lado si caben (como el `flex-wrap` del canvas); si no, uno debajo del otro.
    private func macPair(firstShare: CGFloat, @ViewBuilder _ first: () -> some View, @ViewBuilder and second: () -> some View) -> some View {
        let available = width - 2 * Metrics.gutter
        let sideBySide = available >= 760 && !dynamicTypeSize.isAccessibilitySize
        let layout = sideBySide ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
        let firstWidth = sideBySide ? (available - 12) * firstShare / (firstShare + 1) : nil
        return layout {
            first().frame(width: firstWidth)
            second().frame(maxWidth: .infinity)
        }
    }

    private var macAccounts: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Cuentas").font(.cardTitle).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                bankingLink
            }
            .padding(.bottom, 6)
            if shownAccounts.isEmpty {
                Text("Aún no tienes cuentas de banco ni tarjetas.").font(.subheadline).foregroundStyle(Palette.ink2).padding(.vertical, 8)
            }
            ForEach(shownAccounts) { account in
                Divider()
                NavigationLink { LedgerView(account: account) } label: {
                    HStack(spacing: 10) {
                        accountTile(account)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(account.maskedName).lineLimit(1)
                            Text("\(account.code) · \(account.subtype.title)").font(.subheadline).foregroundStyle(Palette.ink2).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(ledger.cashBalance(of: account).money).fontWeight(.semibold).monospacedDigit()
                    }
                    .foregroundStyle(Palette.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).strokeBorder(Palette.separator, lineWidth: 0.5))
    }

    /// Título de tabla del Mac (13 bold) con un dato gris a la derecha.
    private func macTableTitle(_ title: String, @ViewBuilder detail: () -> some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.cardTitle).fixedSize().accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                detail()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.cardTitle).accessibilityAddTraits(.isHeader)
                detail()
            }
        }
        .padding(.horizontal, 2)
    }

    private var macReceivables: some View {
        VStack(alignment: .leading, spacing: 6) {
            macTableTitle(String(localized: "Facturas por cobrar")) {
                (Text("\(overdueTotal.money) vencido").foregroundStyle(overdueTotal > 0 ? Palette.negative : Palette.ink2)
                 + Text(" · ") + Text("\(receivableTotal.saturatingSubtracting(overdueTotal).money) por vencer"))
                    .font(.subheadline).foregroundStyle(Palette.ink2)
            }
            TableCard {
                Text("Número").frame(width: 64, alignment: .leading)
                Text("Cliente").frame(maxWidth: .infinity, alignment: .leading)
                Text("Estado").frame(width: 120, alignment: .leading)
                Text("Importe").frame(width: 90, alignment: .trailing)
            } rows: {
                if openInvoices.isEmpty {
                    emptyRow(String(localized: "No tienes facturas pendientes de cobro."))
                }
                #if os(macOS)
                // Un clic elige la factura y la muestra en el inspector (canvas `MacInicio`); «Abrir factura», ahí.
                let picked = macInvoice?.id
                ForEach(Array(receivableRows.prefix(8).enumerated()), id: \.element.id) { index, invoice in
                    MacReportRow(isSelected: invoice.id == picked, zebra: !index.isMultiple(of: 2), select: { macInvoiceID = invoice.id }) {
                        ReportCellText(text: invoice.number).lineLimit(1).frame(width: 64, alignment: .leading)
                        Text(invoice.customer?.name ?? String(localized: "Sin cliente")).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        MacCellStatus(chip: StatusChip(invoice: invoice)).frame(width: 120, alignment: .leading)
                        Text(invoice.balanceDue.money).amountColumn(90)
                    }
                    .contextMenu { Button("Abrir factura") { openedInvoice = invoice } }
                }
                #else
                ForEach(Array(receivableRows.prefix(8).enumerated()), id: \.element.id) { index, invoice in
                    NavigationLink { InvoiceDetailView(invoice: invoice) } label: {
                        TableRow {
                            Text(invoice.number).foregroundStyle(Palette.ink2).lineLimit(1).frame(width: 64, alignment: .leading)
                            Text(invoice.customer?.name ?? String(localized: "Sin cliente")).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            StatusChip(invoice: invoice).frame(width: 120, alignment: .leading)
                            Text(invoice.balanceDue.money).amountColumn(90)
                        }
                        .zebra(index, onIOS: true)
                    }
                    .buttonStyle(.plain)
                }
                #endif
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var macPayables: some View {
        let week = Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now
        let thisWeek = bills.filter { $0.isOpen && $0.dueDate <= week }.reduce(Int64(0)) { $0.saturatingAdding($1.balanceDue) }
        let upcoming = bills.filter { $0.isOpen && $0.balanceDue > 0 }.prefix(8)
        return VStack(alignment: .leading, spacing: 6) {
            macTableTitle(String(localized: "Cuentas por pagar · próximas")) {
                Text("\(thisWeek.money) esta semana").font(.subheadline).foregroundStyle(Palette.ink2)
            }
            TableCard {
                Text("Vence").frame(width: 64, alignment: .leading)
                Text("Proveedor").frame(maxWidth: .infinity, alignment: .leading)
                Text("Número").frame(width: 90, alignment: .leading)
                Text("Importe").frame(width: 90, alignment: .trailing)
            } rows: {
                if upcoming.isEmpty {
                    emptyRow(String(localized: "Nada por pagar en las próximas dos semanas."))
                }
                ForEach(Array(upcoming.enumerated()), id: \.element.id) { index, bill in
                    SectionLink(item: .expenses(.bills)) { ExpensesView(fixedSegment: .bills) } label: {
                        TableRow {
                            Text(bill.dueDate.dayMonth).foregroundStyle(bill.dueDate < .now ? Palette.negative : Palette.ink2)
                                .lineLimit(1).frame(width: 64, alignment: .leading)
                            Text(bill.vendor?.name ?? String(localized: "Proveedor")).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            Text(bill.vendorNumber).foregroundStyle(Palette.ink2).lineLimit(1).frame(width: 90, alignment: .leading)
                            Text(bill.balanceDue.money).amountColumn(90)
                        }
                        .zebra(index, onIOS: true)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    // MARK: Inspector (`MacInicio`)

    #if os(macOS)
    /// La factura elegida o, sin elegir (o si ya se cobró), la primera de la tabla, como el canvas.
    private var macInvoice: Invoice? {
        let rows = receivableRows.prefix(8)
        return rows.first { $0.id == macInvoiceID } ?? rows.first
    }

    private func invoiceTitle(_ invoice: Invoice) -> String {
        String(localized: "Factura \(invoice.number)")
    }

    /// «Venció hace 8 días», «Vence hoy», «Vence en 11 días».
    private func dueNote(_ invoice: Invoice) -> String {
        if let days = invoice.daysOverdue() { return String(localized: "Venció hace \(days) días") }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: calendar.startOfDay(for: invoice.dueDate)).day ?? 0
        return days <= 0 ? String(localized: "Vence hoy") : String(localized: "Vence en \(days) días")
    }

    /// Estado, saldo pendiente con su vencimiento, cliente, fechas, importes y la actividad que guarda la factura
    /// (creada, emitida y sus cobros). «Vista por el cliente» y «Recordatorio enviado» del canvas no se guardan.
    @ViewBuilder
    private func invoiceInspector(_ invoice: Invoice) -> some View {
        StatusChip(invoice: invoice, compact: true)
        MacReportFigure(caption: String(localized: "Saldo pendiente"), amount: invoice.balanceDue.money) {
            Text(dueNote(invoice)).foregroundStyle(invoice.daysOverdue() != nil ? Palette.negative : Palette.ink2)
        }
        MacInspectorSection(title: String(localized: "Cliente")) {
            MacInspectorRow(label: String(localized: "Nombre")) {
                if let customer = invoice.customer {
                    Button(customer.name) { openedCustomer = customer }
                        .buttonStyle(.link)
                        .foregroundStyle(Palette.brand)
                        .lineLimit(1)
                } else {
                    Text("Sin cliente").foregroundStyle(Palette.ink2)
                }
            }
            if let customer = invoice.customer {
                MacInspectorRow(String(localized: "Términos"),
                                value: customer.paymentTermsDays == 0 ? String(localized: "Al recibir") : String(localized: "Neto \(customer.paymentTermsDays)"))
            }
        }
        MacInspectorSection(title: String(localized: "Fechas")) {
            MacInspectorRow(String(localized: "Emitida"), value: invoice.issueDate.shortDate)
            MacInspectorRow(String(localized: "Vencimiento"), value: invoice.dueDate.shortDate,
                            color: invoice.daysOverdue() != nil ? Palette.negative : Palette.ink)
        }
        MacInspectorSection(title: String(localized: "Importe")) {
            MacInspectorRow(String(localized: "Total"), value: invoice.total.money)
            MacInspectorRow(String(localized: "Pagado"), value: invoice.amountPaid.money)
            if invoice.creditsApplied > 0 {
                MacInspectorRow(String(localized: "Notas de crédito"), value: "−\(invoice.creditsApplied.money)")
            }
            MacInspectorRow(String(localized: "Saldo"), value: invoice.balanceDue.money, bold: true)
        }
        MacInspectorSection(title: String(localized: "Actividad")) {
            MacInspectorRow(String(localized: "Creada"), value: min(invoice.createdAt, invoice.issueDate).shortDate)
            MacInspectorRow(String(localized: "Emitida"), value: invoice.issueDate.shortDate)
            ForEach((invoice.paymentApplications ?? []).sorted { ($0.payment?.date ?? .distantPast) < ($1.payment?.date ?? .distantPast) }) { application in
                let books = invoice.modelContext.map { Bookkeeper(context: $0) }
                let voided = application.payment.flatMap { books?.isVoided($0) } ?? false
                MacInspectorRow(voided ? String(localized: "Cobro anulado de \(application.amount.money)")
                                    : String(localized: "Cobro de \(application.amount.money)"),
                                value: application.payment?.date.shortDate ?? "—")
            }
        }
    }

    /// «Registrar cobro…» (vidrio), «Enviar recordatorio» y «Abrir factura».
    @ViewBuilder
    private func invoiceActions(_ invoice: Invoice) -> some View {
        Button("Registrar cobro…") { payingInvoice = invoice }.buttonStyle(.primary)
        HStack(spacing: 8) {
            ShareLink(item: invoice.reminderText, subject: Text("Recordatorio de pago")) { Text("Enviar recordatorio") }
                .buttonStyle(.secondary)
            Button("Abrir factura") { openedInvoice = invoice }.buttonStyle(.secondary)
        }
    }
    #endif

    // MARK: - Primera vez (`EstadoVacio`)

    /// Un paso de «Primeros pasos»: qué hacer, para qué sirve y adónde lleva.
    struct SetupStep: Identifiable {
        enum Action {
            /// Abre un editor en una hoja.
            case sheet(NewItem)
            /// Impuestos › Tasas (en el iPad y el Mac, la página Impuestos de la barra lateral).
            case taxes
            /// La factura, para registrar su cobro.
            case invoice(Invoice)
        }
        let id: String
        let title: String
        let detail: String
        let done: Bool
        let action: Action?
        /// Se puede abrir aunque esté hecho (el sales tax: añadir la tasa de la ciudad).
        var opensWhenDone = false
    }

    /// Pasos del MVP, en el orden en que se hacen (el canvas incluye importar el banco y escanear recibos, que son de
    /// la fase 2). Cada uno dice para qué sirve y abre directamente su sitio.
    private var steps: [SetupStep] {
        if let steps = computed.steps { return steps }
        let steps = freshSteps
        computed.steps = steps
        return steps
    }

    private var freshSteps: [SetupStep] {
        let company = companies.first
        let stateTax = StateSalesTax.forState(company?.state ?? "")
        let noStateTax = stateTax.map { $0.rateMillionths == nil && !$0.hasLocalTaxOnly } ?? false
        let hasTax = company?.defaultTaxGroupID != nil
        let defaultGroup = taxGroups.first { $0.id == company?.defaultTaxGroupID }
        let defaultRate = taxRates.first { $0.id == company?.defaultTaxGroupID }
        let taxDetail: String = if let defaultGroup {
            String(localized: "Tus facturas cobran \(defaultGroup.name) (\(StateTaxNote.percent(defaultGroup.combinedRateMillionths))). Si no es la tasa de tu dirección, cámbiala en Impuestos.")
        } else if let defaultRate {
            String(localized: "Tus facturas cobran \(defaultRate.name) (\(StateTaxNote.percent(defaultRate.rateMillionths))). Si tu ciudad o condado cobra más, abre Impuestos y elige «Nueva tasa»: la sumamos a esta.")
        } else if hasTax {
            String(localized: "Tus facturas ya cobran el impuesto predeterminado. Añade la tasa de tu ciudad o condado si la hay.")
        } else if noStateTax, let stateTax {
            String(localized: "\(stateTax.name) no tiene sales tax estatal. Si vendes en otro estado, añade su tasa.")
        } else {
            String(localized: "Para que tus facturas cobren el impuesto de tu estado y tu ciudad. Sin tasa, salen sin impuesto.")
        }
        // Hecho con el saldo de apertura o con un banco conectado (1.5). La apertura se cuenta en la base (antes se
        // recorrían todas las líneas con su asiento: con 6.000 líneas, la mayor parte del dibujo de Inicio); leer las
        // líneas sigue haciendo que Inicio se vuelva a dibujar al registrarla.
        _ = journalLines.count
        let hasOpening = ((try? Bookkeeper(context: modelContext).hasOpeningBalances()) ?? false)
            || bankConnections.contains { $0.status != .disconnected }
        let openInvoice = receivableRows.first
        return [
            SetupStep(id: "company", title: String(localized: "Crea tu empresa"),
                      detail: String(localized: "Tus datos salen en tus facturas; los cambias en Ajustes."), done: true, action: nil),
            SetupStep(id: "tax", title: String(localized: "Configura tu sales tax"), detail: taxDetail,
                      done: hasTax || noStateTax, action: .taxes, opensWhenDone: true),
            SetupStep(id: "bank", title: String(localized: "Pon el saldo de tu banco"),
                      detail: String(localized: "Conéctalo, importa un archivo o escríbelo a mano"),
                      done: hasOpening, action: .sheet(.bankBalance)),
            SetupStep(id: "customer", title: String(localized: "Añade tu primer cliente"),
                      detail: String(localized: "Lo necesitas para facturarle; guarda su correo y sus condiciones de pago."),
                      done: !customers.isEmpty, action: .sheet(.customer)),
            SetupStep(id: "invoice", title: String(localized: "Crea tu primera factura"),
                      detail: String(localized: "Sale con su número y el sales tax, y queda por cobrar hasta que te paguen."),
                      done: !invoices.isEmpty, action: .sheet(.invoice)),
            SetupStep(id: "payment", title: String(localized: "Registra tu primer cobro"),
                      detail: openInvoice == nil && invoices.isEmpty
                        ? String(localized: "Primero crea una factura. Cuando te la paguen, el cobro la salda y el dinero entra al banco.")
                        : String(localized: "Cuando te paguen, la factura queda cobrada y el dinero entra al banco."),
                      done: !payments.isEmpty,
                      action: openInvoice.map { .invoice($0) } ?? (invoices.isEmpty ? .sheet(.invoice) : nil)),
            SetupStep(id: "expense", title: String(localized: "Registra un gasto"),
                      detail: String(localized: "Para saber cuánto ganas de verdad y tener el recibo guardado."),
                      done: !expenses.isEmpty, action: .sheet(.expense)),
        ]
    }

    /// La tarjeta del tablero: mientras queden pasos y no se haya ocultado (los libros de ejemplo los tienen todos).
    private var showsSetupCard: Bool { !setupStepsHidden && steps.contains { !$0.done } }

    private var firstUse: some View {
        let done = steps.filter(\.done).count
        let hasCash = journalLines.contains { $0.entry?.source == .opening }
        return VStack(alignment: .leading, spacing: 0) {
            companyMenu
                .padding(.horizontal, Metrics.gutter)

            VStack(spacing: 8) {
                // Del tamaño y peso de los demás iconos de estado (repaso visual, build 56).
                Image(systemName: "chart.bar")
                    .font(.system(size: Metrics.stateIcon))
                    .foregroundStyle(Palette.ink2)
                    .padding(.bottom, 6)
                    .accessibilityHidden(true)
                Text("Aquí verás cómo va tu negocio")
                    .font(.title2.weight(.bold)).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Cuando registres ventas y gastos, aquí verás tu efectivo, tu ganancia del mes y el sales tax que debes.")
                    .font(.subheadline).foregroundStyle(Palette.ink2)
                    .frame(maxWidth: 300)
                Button("Crear tu primera factura") { write(.invoice) }
                    .buttonStyle(.primaryCompact)
                    .padding(.top, 10)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 32).padding(.top, 30).padding(.bottom, 6)

            // Con el saldo del alta, el efectivo ya se ve (el usuario lo echaba en falta: salía $0).
            if hasCash {
                cashHeader(amountSize: 30)
                    .padding(18)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.top, 20)
            }

            // «Ocultar» también con los libros vacíos: quien ya conoce la app no tenía cómo quitar la lista (pedido del
            // usuario, 11-nov). Aquí se queda la cabecera con «Mostrar» para volver a verla; es la misma preferencia
            // del aparato que la tarjeta del tablero.
            SectionHeader(title: String(localized: "Primeros pasos")) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(done) de \(steps.count)").font(.subheadline).foregroundStyle(Palette.ink2)
                    Button(setupStepsHidden ? "Mostrar" : "Ocultar") { setupStepsHidden.toggle() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Palette.brand)
                        .frame(minHeight: Metrics.target)
                        .accessibilityLabel(setupStepsHidden ? "Mostrar primeros pasos" : "Ocultar primeros pasos")
                }
            }
            .recorridoObjetivo("home.firstSteps")
            .id("home.firstSteps")
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 26).padding(.bottom, 8)

            if !setupStepsHidden {
                VStack(spacing: 0) {
                    ProgressView(value: Double(done), total: Double(steps.count))
                        .tint(Palette.brand)
                        .accessibilityLabel("Progreso de configuración")
                        .accessibilityValue(Text("\(done) de \(steps.count)"))
                        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 14)
                    ForEach(steps) { step in
                        Divider().padding(.leading, 16 + 22 + 12)
                        stepRow(step)
                    }
                }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
                .padding(.horizontal, Metrics.gutter)
            }
        }
        .padding(.top, 4).padding(.bottom, 24)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
    }

    /// «Primeros pasos» en el tablero: solo los pendientes, con «Ocultar».
    private var setupCard: some View {
        let pending = steps.filter { !$0.done }
        let done = steps.count - pending.count
        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Primeros pasos").font(.headline).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    Text("\(done) de \(steps.count)").font(.subheadline).foregroundStyle(Palette.ink2)
                }
                Spacer(minLength: 8)
                Button("Ocultar") { setupStepsHidden = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.brand)
                    .frame(minHeight: Metrics.target)
                    .accessibilityLabel("Ocultar primeros pasos")
            }
            .padding(.horizontal, 16).padding(.top, 8)
            ProgressView(value: Double(done), total: Double(steps.count))
                .tint(Palette.brand)
                .accessibilityHidden(true)
                .padding(.horizontal, 16).padding(.bottom, 10)
            ForEach(pending) { step in
                Divider().padding(.leading, 16 + 22 + 12)
                stepRow(step)
            }
        }
        .homeCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Primeros pasos")
    }

    /// La fila con su objetivo del tutorial de seguir (`home.paso.customer`…), solo si se puede tocar: si ya está
    /// hecha, el tutorial salta su grupo.
    private func stepRow(_ step: SetupStep) -> some View {
        let enabled = step.action != nil && (!step.done || step.opensWhenDone)
        return stepRowContent(step, enabled: enabled)
            .recorridoObjetivo("home.paso.\(step.id)", si: enabled)
            .id("home.paso.\(step.id)")
    }

    @ViewBuilder
    private func stepRowContent(_ step: SetupStep, enabled: Bool) -> some View {
        switch step.action {
        case .taxes where enabled:
            SectionLink(item: .taxes(.salesTax)) { TaxesView(tab: .rates) } label: { stepLabel(step, enabled: true) }
                .buttonStyle(.plain)
                .modifier(StepAccessibility(done: step.done))
        case .invoice(let invoice) where enabled:
            NavigationLink { InvoiceDetailView(invoice: invoice) } label: { stepLabel(step, enabled: true) }
                .buttonStyle(.plain)
                .modifier(StepAccessibility(done: step.done))
        case .sheet(let item) where enabled:
            // Como el «+»: en solo lectura, la pantalla de suscripción (3.er tester de Userbrain, 16-nov: el saldo del banco
            // se abría y al guardar salía «tu suscripción terminó» sin haberse suscrito nunca).
            Button { write(item) } label: { stepLabel(step, enabled: true) }
                .buttonStyle(.plain)
                .modifier(StepAccessibility(done: step.done))
        default:
            // Sin `.disabled`: el paso hecho se ve con su círculo verde a pleno color, como en el canvas.
            stepLabel(step, enabled: false)
                .accessibilityElement(children: .combine)
                .modifier(StepAccessibility(done: step.done))
        }
    }

    /// Círculo (verde con ✓ si está hecho), título y para qué sirve, y el chevron si se puede abrir.
    private func stepLabel(_ step: SetupStep, enabled: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if step.done {
                    Image(systemName: "checkmark").font(.caption.weight(.heavy)).foregroundStyle(.white)
                        .frame(width: 22, height: 22).background(Palette.green, in: Circle())
                } else {
                    Circle().strokeBorder(Palette.chevron, lineWidth: 1.5).frame(width: 22, height: 22)
                }
            }
            .padding(.top, 1)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title).foregroundStyle(step.done ? Palette.ink2 : Palette.ink)
                Text(step.detail).font(.footnote).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if enabled {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.chevron)
                    .frame(maxHeight: .infinity)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(minHeight: Metrics.target)
        .contentShape(Rectangle())
    }
}

/// «Completado» / «Pendiente» de un paso para VoiceOver.
private struct StepAccessibility: ViewModifier {
    let done: Bool
    func body(content: Content) -> some View {
        content.accessibilityValue(done ? Text("Completado") : Text("Pendiente"))
    }
}

// MARK: - Filas del canvas

private extension View {
    /// Tarjeta de Inicio: la celda de radio 24 y, en el Mac, su filete de 0,5 pt.
    func homeCard() -> some View {
        background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            #if os(macOS)
            .overlay(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).strokeBorder(Palette.separator, lineWidth: 0.5))
            #endif
    }
}

/// Fila del canvas `Home`: icono opcional, título `.body` y subtítulo `.footnote` gris, importe a la derecha y chevron.
/// Con letra de accesibilidad, todo en columna.
private struct HomeRow<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var chevron = true
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        HStack(spacing: 10) {
            layout {
                leading
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body).foregroundStyle(Palette.ink).lineLimit(stacked ? nil : 1)
                    if let subtitle {
                        Text(subtitle).font(.footnote).foregroundStyle(Palette.ink2).lineLimit(stacked ? nil : 1)
                            .truncationMode(.middle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
                trailing.fixedSize(horizontal: !stacked, vertical: false)
            }
            if chevron {
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.chevron)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 8)
        .frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension HomeRow where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, chevron: Bool = true, @ViewBuilder leading: () -> Leading) {
        self.init(title: title, subtitle: subtitle, chevron: chevron, leading: leading, trailing: { EmptyView() })
    }
}

extension Decimal {
    var doubleValue: Double { NSDecimalNumber(decimal: self).doubleValue }
}

#Preview {
    NavigationStack { HomeView() }.modelContainer(SampleData.makeContainer())
}

/// «🔒 Libros cerrados hasta el 31 oct 2026» en Inicio: el cierre a la vista antes de registrar nada (QA Hudson, H02).
/// Lleva a Cierre de periodo.
private struct ClosedBooksLine: View {
    let lockDate: Date

    var body: some View {
        SectionLink(item: .accounting(.close)) {
            PeriodCloseView()
        } label: {
            Label(String(localized: "Libros cerrados hasta el \(lockDate.shortDate)"), systemImage: "lock.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.indigo)
                #if os(iOS)
                .frame(minHeight: Metrics.target)
                #endif
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Abre Cierre de periodo"))
    }
}

/// Lo caro de Inicio (el libro mayor y lo que sale de él, el apartado para impuestos y las citas de hoy), calculado **una
/// vez por evaluación de `body`**. Antes cada propiedad lo volvía a calcular: un solo dibujo armaba el libro mayor 85
/// veces, recorriendo cada vez todas las líneas con su asiento (9 s con 6.000 líneas en Debug). `body` lo vacía al
/// empezar, así que nunca dura más que los datos de los que sale: cualquier cambio en ellos vuelve a evaluar `body`. No
/// es estado observable: guardarlo no redibuja nada.
final class HomeComputations {
    var ledger: Ledger?
    var statements: [DateInterval: IncomeStatement] = [:]
    var usedAccountIDs: Set<UUID>?
    /// `.some(nil)`: calculado, y no hay apartado que enseñar.
    var setAside: EstimatedTaxSummary??
    var today: TodayAppointments?
    /// Los primeros pasos: «Pon el saldo de tu banco» recorre todas las líneas con su asiento buscando la apertura.
    var steps: [HomeView.SetupStep]?

    func reset() {
        ledger = nil
        statements = [:]
        usedAccountIDs = nil
        setAside = nil
        today = nil
        steps = nil
    }
}
