import ChirograCore
import ChirograData
import SwiftData
import SwiftUI

/// Reportes, calculados con `ReportBuilder` a partir de las líneas contabilizadas.
/// - iPhone (y la columna estrecha del iPad): `ReportePyG`. «Resultados» con segmentado Mes · Trimestre · Año, la
///   ganancia neta con su gráfica frente al periodo anterior, los grupos de cuentas como listas agrupadas y «Otros
///   reportes» con iconos tipo Ajustes. Los demás reportes, con la misma forma de lista.
/// - iPad: `iPadPyG` / `iPadPyGV`: «Comparar con periodo anterior» y la tabla en grupos de radio 24. Los otros reportes
///   están en la barra lateral.
/// - Mac: `MacPyG`, `MacBalance`, `MacBalanza`, `MacAntigCobrar`, `MacAntigPagar`, `MacSalesTax`: cajas de cifras,
///   el estado como documento (cabecera centrada, sangrías, subrayado doble) y tablas con cebra.
struct ReportsView: View {
    enum Kind: String, CaseIterable, Identifiable {
        case income = "Resultados"
        case balance = "Balance general"
        case trial = "Balanza"
        /// Fase 2: estado de flujo de efectivo (método indirecto, `CashFlowLayout`).
        case cashFlow = "Flujo de efectivo"
        case receivables = "Por cobrar"
        case payables = "Por pagar"
        case salesTax = "Sales tax"
        /// Fase 2: real contra presupuesto, con la lista y el editor de presupuestos (`Budgets/BudgetsView.swift`).
        case budget = "Presupuesto"
        var id: String { rawValue }

        /// Reportes con selector de base caja / devengado.
        var usesBasis: Bool { [.income, .balance, .trial, .cashFlow].contains(self) }

        /// Nombre completo: título en iPad y Mac, y lista «Reportes» de la barra lateral.
        var fullTitle: String {
            switch self {
            case .income: String(localized: "Estado de resultados")
            case .balance: String(localized: "Balance general")
            case .trial: String(localized: "Balanza de comprobación")
            case .cashFlow: String(localized: "Flujo de efectivo")
            case .receivables: String(localized: "Antigüedad por cobrar")
            case .payables: String(localized: "Antigüedad por pagar")
            case .salesTax: String(localized: "Impuesto sobre ventas")
            case .budget: String(localized: "Presupuesto contra real")
            }
        }

        /// Icono de «Otros reportes» (`ReportePyG`): símbolo blanco sobre un color del sistema.
        var tile: (symbol: String, color: Color) {
            switch self {
            case .income: ("chart.bar.xaxis", Palette.indigo)
            case .balance: ("scalemass", Palette.blue)
            case .trial: ("tablecells", Palette.teal)
            case .cashFlow: ("arrow.left.arrow.right", Palette.green)
            case .receivables: ("clock", Palette.orange)
            case .payables: ("clock.arrow.circlepath", Palette.red)
            case .salesTax: ("percent", Palette.purple)
            case .budget: ("target", Palette.indigo)
            }
        }
    }

    enum Period: String, CaseIterable, Identifiable {
        case month = "Mes", quarter = "Trimestre", year = "Año", custom = "Personalizado"
        var id: String { rawValue }

        /// Periodo de calendario que contiene hoy, desplazado `offset` periodos. `custom` no tiene uno propio:
        /// lo resuelve la vista con las fechas elegidas.
        func interval(offset: Int = 0, calendar: Calendar = .current) -> DateInterval {
            let component: Calendar.Component = switch self { case .month, .custom: .month; case .quarter: .quarter; case .year: .year }
            let step = self == .quarter ? 3 : 1
            let date = calendar.date(byAdding: self == .quarter ? .month : component, value: offset * step, to: .now) ?? .now
            return calendar.dateInterval(of: component, for: date) ?? DateInterval(start: date, duration: 0)
        }
    }

    /// Qué dirección es favorable para colorear la variación.
    private enum Trend { case upIsGood, downIsGood }

    /// En la barra lateral de iPad y Mac cada reporte es una entrada propia; sin él (iPhone), Resultados con la lista
    /// «Otros reportes» al final.
    var fixedKind: Kind? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if os(iOS)
    @LayoutSizeClass private var sizeClass
    #endif
    @ScaledMetric(relativeTo: .body) private var amountColumn: CGFloat = Self.amountColumnBase
    @ScaledMetric(relativeTo: .body) private var percentColumn: CGFloat = 64
    @ScaledMetric(relativeTo: .body) private var bucketColumn: CGFloat = Self.bucketColumnBase
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @CompanyQuery private var journalLines: [JournalLine]
    /// Saldo a favor aplicado: no crea asiento, pero cambia lo reconocido en base caja (clave de la caché).
    @CompanyQuery private var creditApplications: [CreditApplication]
    @CompanyQuery private var invoices: [Invoice]
    @CompanyQuery private var bills: [Bill]
    @ActiveCompanyQuery private var companies: [Company]
    @CompanyQuery(sort: \Customer.name) private var customers: [Customer]
    @CompanyQuery(sort: \Vendor.name) private var vendors: [Vendor]
    @CompanyQuery(sort: \TaxRate.name) private var taxRates: [TaxRate]
    @CompanyQuery private var entries: [JournalEntry]
    /// «Crear mi primera factura» del aviso de libros vacíos.
    @State private var creatingInvoice = false
    /// Base caja / devengado, recordada por empresa en el aparato (`ReportBasis.swift`).
    @ReportBasisSetting private var basis
    /// Líneas en base caja y las del flujo de efectivo (con su asiento), calculadas una vez por cambio en el diario.
    @State private var linesMemo = ReportMemo<[LedgerLine]>()
    /// «Exportar para mi contador» (`AccountantExportView`).
    @State private var exportingPackage = false

    #if DEBUG
    /// `-qa.periodo mes|trimestre|año` (solo Debug).
    @State private var period: Period = Self.qaPeriod

    private static var qaPeriod: Period {
        switch UserDefaults.standard.string(forKey: "qa.periodo") {
        case "trimestre": .quarter
        case "año": .year
        default: .month
        }
    }
    #else
    @State private var period: Period = .month
    #endif
    @State private var compare = true
    /// Periodos hacia atrás desde el que contiene hoy (H04, 1.3): 0 el actual, −1 el anterior… Al cambiar entre Mes,
    /// Trimestre y Año vuelve a 0.
    @State private var periodOffset = Self.qaPeriodOffset
    @State private var customStart = Period.month.interval().start
    @State private var customEnd = Period.month.interval().end.addingTimeInterval(-1)
    @State private var editingRange = false
    @State private var width: CGFloat = 0
    /// Fecha de corte de balance, balanza y antigüedad («Al 31 oct 2026»).
    @State private var asOf = Date.now
    /// Trimestre del sales tax en pantallas anchas (`MacSalesTax`): 0 el actual, −1 el anterior…
    @State private var taxQuarter = 0
    #if os(macOS)
    /// Fila elegida del reporte para el inspector del Mac (clave de `macRowKeys`); sin elegir, la primera.
    @State private var macPick: String?
    @State private var openedAccount: Account?
    @State private var openedCustomer: Customer?
    @State private var openedVendor: Vendor?
    @State private var payingAgency: AgencyRow?
    #endif

    private var kind: Kind {
        #if DEBUG
        // `-qa.reporte balance|trial|cashFlow|receivables|payables|salesTax|budget` con `-qa.seccion reports` (solo Debug).
        if fixedKind == nil, let qa = Self.qaKind { return qa }
        #endif
        return fixedKind ?? .income
    }

    #if DEBUG
    /// `-qa.reporte <kind>` (solo Debug); también lo usa `-qa.pestana reports` del iPhone.
    static var qaKind: Kind? {
        UserDefaults.standard.string(forKey: "qa.reporte").flatMap { raw in Kind.allCases.first { "\($0)" == raw } }
    }
    #endif

    private var ledger: Ledger { Ledger(accounts: accounts, lines: journalLines) }

    /// Líneas de los reportes en la base elegida. En devengo, las de siempre (las mismas cifras que antes de la fase 2);
    /// en caja, `cashBasisLedgerLines()`. El flujo de efectivo las necesita con su asiento (para la depreciación), así que
    /// las pide a `Bookkeeper` también en devengo.
    private var basisLines: [LedgerLine] {
        let effective = kind.usesBasis ? basis : .accrual
        guard effective == .cash || kind == .cashFlow else { return ledger.lines }
        let key = "\(effective.rawValue)|\(journalLines.count)|\(entries.count)|\(creditApplications.cacheKey)|\(CompanySession.key(CompanySession.scope))"
        return linesMemo.value(for: key) { (try? Bookkeeper(context: context).ledgerLines(basis: effective)) ?? [] }
    }

    private func incomeStatement(_ interval: DateInterval) -> IncomeStatement {
        ReportBuilder.incomeStatement(accounts: ledger.ledgerAccounts, lines: basisLines, from: interval.start, to: interval.end)
    }

    /// Flujo de efectivo del periodo (`from` y `to` incluidos).
    private func cashFlowStatement(_ interval: DateInterval) -> CashFlowStatement {
        ReportBuilder.cashFlow(accounts: ledger.ledgerAccounts, lines: basisLines, from: interval.start, to: interval.end.addingTimeInterval(-1))
    }

    /// Texto de la base para los subtítulos («base caja»); los reportes sin base no lo llevan.
    private var basisText: String { basis.subtitle }

    // MARK: Medidas

    #if os(macOS)
    private static let amountColumnBase: CGFloat = 120
    private static let bucketColumnBase: CGFloat = 96
    #else
    private static let amountColumnBase: CGFloat = 116
    private static let bucketColumnBase: CGFloat = 104
    #endif

    private var isMac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    /// Diseño del iPhone: pantalla o columna estrecha, poco ancho o letra de accesibilidad muy grande.
    private var isPhone: Bool {
        #if os(iOS)
        if sizeClass == .compact { return true }
        #endif
        return dynamicTypeSize >= .accessibility3 || (width > 0 && width - 40 < (isMac ? 480 : 560))
    }

    private var margin: CGFloat { isPhone ? Metrics.gutter : 20 }
    /// iPad: los reportes a ancho de lectura y centrados, con el mismo margen a cada lado (todos menos Presupuesto, que es
    /// su propia página). A todo el ancho del iPad en horizontal las cifras quedaban a media pantalla del nombre (pedido
    /// del usuario, 21-nov). En el Mac no hace falta: el inspector ya estrecha el reporte.
    private var readableWidth: CGFloat? {
        // 820: las cuatro tarjetas grandes de Flujo de efectivo caben en una fila (`KPIGrid`, 192 pt cada una).
        !isPhone && !isMac && [.income, .balance, .trial, .cashFlow, .receivables, .payables, .salesTax].contains(kind) ? 820 : nil
    }
    private var contentWidth: CGFloat { min(max(0, width - 2 * margin), readableWidth ?? .infinity) }
    private var companyName: String {
        companies.first?.name ?? ""
    }
    private var currencyCode: String { companies.first?.currencyCode ?? "USD" }

    var body: some View {
        // Presupuestos: su propia página (lista de presupuestos, editor y real contra presupuesto).
        if kind == .budget { BudgetsView() } else { reportBody }
    }

    private var reportBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if entries.isEmpty { ReportsIntro { creatingInvoice = true }.padding(.top, isPhone ? 4 : 0).padding(.bottom, 16) }
                if isPhone { phoneContent } else { wideContent }
            }
            .padding(.horizontal, margin)
            .padding(.top, isPhone ? 0 : 8)
            .padding(.bottom, 28)
            .frame(maxWidth: isPhone ? 720 : readableWidth.map { $0 + 2 * margin } ?? .infinity, alignment: .leading)
            // Los estrechos, centrados: el mismo margen a cada lado (pedido del usuario, 21-nov).
            .frame(maxWidth: .infinity, alignment: isPhone || readableWidth != nil ? .center : .leading)
        }
        .recorridoDesplazable()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(Palette.background)
        .recorridoPantalla(.reports)
        // En el iPhone con letra de accesibilidad, el nombre corto: el largo se cortaba («Antigüedad por cobr…», QA del 10-nov).
        // Si no, el nombre completo, el mismo de la fila de «Más» y de la barra lateral; Resultados llevaba el corto y en
        // inglés no casaban («Profit & loss» frente a «Profit and loss»; repaso visual, build 56).
        .navigationTitle(isPhone && dynamicTypeSize.isAccessibilitySize
                         ? String(localized: String.LocalizationValue(kind.rawValue)) : kind.fullTitle)
        #if os(macOS)
        .navigationSubtitle(subtitle)
        #endif
        .headerTitle()
        #if os(macOS)
        .macInspectorToggle()
        #endif
        .toolbar { toolbar }
        .sheet(isPresented: $editingRange) { rangeEditor }
        .onChange(of: period) { _, newValue in if newValue != .custom { periodOffset = 0 } }
        #if DEBUG
        .task {
            guard UserDefaults.standard.bool(forKey: "qa.periodoFechas") else { return }
            try? await Task.sleep(for: .seconds(1))
            editingRange = true
        }
        #endif
        .sheet(isPresented: $creatingInvoice) { NavigationStack { InvoiceEditorView() }.editorSheetSizing() }
        .sheet(isPresented: $exportingPackage) { NavigationStack { AccountantExportView(initialInterval: interval()) }.editorSheetSizing() }
        #if DEBUG
        // `-qa.contador 1` abre «Exportar para mi contador» (solo Debug).
        .task {
            guard UserDefaults.standard.bool(forKey: "qa.contador") else { return }
            try? await Task.sleep(for: .seconds(1))
            exportingPackage = true
        }
        #endif
        #if os(macOS)
        .macReportInspector(title: macInspectorTitle, hasSelection: macSelectedKey != nil, placeholder: macPlaceholder,
                            selectionKey: macPick, qaSelectRow: { index in
                                let keys = macRowKeys
                                if keys.indices.contains(index) { macPick = keys[index] }
                            }) {
            macInspector
        } actions: {
            macInspectorActions
        }
        .navigationDestination(item: $openedAccount) { LedgerView(account: $0) }
        .navigationDestination(item: $openedCustomer) { CustomerDetailView(customer: $0) }
        .navigationDestination(item: $openedVendor) { VendorDetailView(vendor: $0) }
        .sheet(item: $payingAgency) { row in
            NavigationStack { SalesTaxPaymentView(owed: salesTaxPayable, agencyID: row.id, amount: row.balance) }.editorSheetSizing()
        }
        #endif
    }

    // MARK: Barra

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if !isPhone {
            switch kind {
            case .income, .cashFlow:
                #if os(macOS)
                ToolbarItem(placement: .primaryAction) { periodMenu }
                ToolbarItem(placement: .primaryAction) { comparePicker }
                #else
                ToolbarItem(placement: .primaryAction) { periodPicker.fixedSize() }
                #endif
            case .balance, .trial, .receivables, .payables:
                ToolbarItem(placement: .primaryAction) { asOfPicker }
            case .salesTax:
                ToolbarItem(placement: .primaryAction) { quarterPicker }
                ToolbarItem(placement: .primaryAction) {
                    SectionLink(item: .taxes(.salesTax)) { TaxesView() } label: {
                        HStack(spacing: 6) { Image(systemName: "checkmark.circle"); Text("Registrar pago") }
                    }
                    .headerButton()
                }
            case .budget: ToolbarItem(placement: .primaryAction) { EmptyView() }
            }
            if kind.usesBasis {
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 2) {
                        BasisPicker(basis: $basis, compact: true)
                        TermHelp(.accountingBasis)
                    }
                }
            }
        }
        ToolbarItem(placement: .primaryAction) { exportMenu }
    }

    /// «Exportar»: el CSV y el PDF del reporte y, en los estados, el paquete para el contador.
    private var exportMenu: some View {
        Menu {
            ShareLink(item: csvFile, preview: SharePreview("\(csvFile.name).csv")) {
                Label("CSV (hoja de cálculo)", systemImage: "tablecells")
            }
            if let document = pdfDocument {
                let file = LazyReportPDF(name: document.title, documents: [document], companyName: companyName)
                ShareLink(item: file, preview: SharePreview(document.title + ".pdf")) {
                    Label("PDF", systemImage: "doc.richtext")
                }
            }
            Divider()
            Button { exportingPackage = true } label: {
                // El de exportar y no la caja, que es «Archivar» (repaso visual, build 56).
                Label("Exportar para mi contador…", systemImage: "square.and.arrow.up")
            }
        } label: {
            if isPhone { Label("Exportar", systemImage: "square.and.arrow.up").labelStyle(.iconOnly) }
            else { HStack(spacing: 6) { Image(systemName: "square.and.arrow.up"); Text("Exportar") } }
        }
        .menuIndicator(.hidden)
        .headerButton()
        .accessibilityLabel("Exportar")
    }

    private var asOfPicker: some View {
        DatePicker("Al", selection: $asOf, in: ...Date.now, displayedComponents: .date)
            .fixedSize()
            .accessibilityLabel("Fecha de corte")
    }

    /// `MacPyG`: menú con Mes, Trimestre, Año y «Elegir fechas…», con el rango en la etiqueta.
    private var periodMenu: some View {
        Menu {
            Picker("Periodo", selection: $period) {
                ForEach([Period.month, .quarter, .year]) { option in
                    Text(option.localizedTitle).tag(option)
                }
                if period == .custom { Text(Period.custom.localizedTitle).tag(Period.custom) }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Elegir fechas…") { editingRange = true }
        } label: {
            HStack(spacing: 6) { Image(systemName: "calendar"); Text(rangeLabel) }
        }
        .headerButton()
        .accessibilityLabel("Periodo")
        .accessibilityValue(rangeLabel)
    }

    /// `MacPyG`: «Solo periodo | Vs. anterior».
    private var comparePicker: some View {
        Picker("Comparación", selection: $compare) {
            Text("Solo periodo").tag(false)
            Text("Vs. anterior").tag(true)
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }

    private var periodPicker: some View {
        FilterPicker(title: String(localized: "Periodo"), options: [Period.month, .quarter, .year], selection: $period) {
            $0.localizedTitle
        }
    }

    private var rangeEditor: some View {
        let start = Binding(get: { interval().start }, set: { customStart = $0; customEnd = max(customEnd, $0); period = .custom })
        let end = Binding(get: { interval().end.addingTimeInterval(-1) }, set: { customEnd = $0; customStart = min(customStart, $0); period = .custom })
        return NavigationStack {
            Form {
                DatePicker("Desde", selection: start, displayedComponents: .date)
                DatePicker("Hasta", selection: end, displayedComponents: .date)
                if isAwayFromCurrent {
                    Button(String(localized: "Volver al periodo actual")) {
                        backToCurrent()
                        editingRange = false
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Fechas del periodo")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { editingRange = false }.headerButton() }
            }
        }
        .frame(minWidth: isMac ? 360 : nil, minHeight: isMac ? 200 : nil)
        .presentationDetents([.medium])
    }

    // MARK: Textos del periodo

    /// Un solo patrón en iPhone y Mac: «Empresa · base» («Rios Design & Build · base devengado»), sin repetir el nombre
    /// del reporte, que ya es el título; la antigüedad lleva lo vencido y Sales tax solo la empresa (repaso visual,
    /// build 56). La fecha de corte está en su selector.
    private var subtitle: String {
        switch kind {
        case .income, .balance, .trial, .cashFlow: String(localized: "\(companyName) · \(basisText)")
        case .receivables: String(localized: "\(companyName) · \(lateTotal(receivablesReport).money) vencido")
        case .payables: String(localized: "\(companyName) · \(lateTotal(payablesReport).money) vencido")
        case .salesTax: companyName
        case .budget: ""
        }
    }

    private func lateTotal(_ report: AgingReport) -> Int64 { report.total.saturatingSubtracting(report.total(for: .current)) }

    /// Rango de los estados en el documento del Mac y el PDF: «Octubre de 2026 · devengado · USD» o, con fecha de
    /// corte, «Al 31 oct 2026 · devengado · USD».
    private var periodRange: String { String(localized: "\(rangeTitle) · \(basisText) · \(currencyCode)") }
    private var asOfRange: String { String(localized: "Al \(asOf.shortDate) · \(basisText) · \(currencyCode)") }

    /// Número del trimestre (1 a 4) de una fecha.
    private func quarterNumber(_ date: Date) -> Int { (Calendar.current.component(.month, from: date) - 1) / 3 + 1 }

    /// «Octubre de 2026», «T4 2026 (oct–dic)» o «1 ene – 31 dic 2026».
    private var rangeTitle: String {
        switch period {
        case .month: periodName(offset: 0)
        case .quarter: "\(periodName(offset: 0)) (\(rangeLabel))"
        case .year, .custom: rangeLabel
        }
    }

    /// «Octubre de 2026», «T4 2026» o «2026».
    private func periodName(offset: Int) -> String {
        let start = interval(offset: offset).start
        switch period {
        case .month, .custom: return start.monthYear
        case .quarter: return quarterTitle(of: start)
        case .year: return start.formatted(.appDateTime.year())
        }
    }

    /// Periodo anterior en corto: «septiembre», «T3», «2025».
    private var previousName: String {
        let start = interval(offset: -1).start
        switch period {
        case .month, .custom: return start.formatted(.appDateTime.month(.wide))
        case .quarter: return String(localized: "T\(quarterNumber(start))")
        case .year: return start.formatted(.appDateTime.year())
        }
    }

    private var rangeLabel: String {
        let current = interval()
        return (current.start..<current.end.addingTimeInterval(-1)).formatted(.interval.day().month(.abbreviated).year().locale(.appText))
    }

    /// Periodo mostrado, o el anterior de igual duración (`offset: -1`).
    private func interval(offset: Int = 0) -> DateInterval {
        guard period == .custom else { return period.interval(offset: offset + periodOffset) }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: min(customStart, customEnd))
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: max(customStart, customEnd))) ?? start
        let length = end.timeIntervalSince(start)
        return DateInterval(start: start.addingTimeInterval(Double(offset) * length), duration: length)
    }

    /// Encabezado de columna: «Oct 2026», «T4 2026», «2026»; en rangos personalizados, «Actual» / «Anterior».
    /// `short`: solo el mes («Sep»), como la nota de las filas del iPhone.
    private func columnTitle(offset: Int, short: Bool = false) -> String {
        let start = interval(offset: offset).start
        let year = start.formatted(.appDateTime.year())
        switch period {
        case .month: return short ? start.shortMonth.sentenceCased : "\(start.shortMonth.sentenceCased) \(year)"
        case .quarter: return quarterTitle(of: start)
        case .year: return year
        case .custom: return offset == 0 ? String(localized: "Actual") : String(localized: "Anterior")
        }
    }

    // MARK: - Estados como secciones

    private struct Line: Identifiable {
        enum Style { case line, total, result, grand }
        let name: String
        var amount: Int64
        var previous: Int64? = nil
        var trend: Trend? = nil
        var style: Style = .line
        /// Cuenta de la fila (las de totales y resultados no tienen).
        var account: LedgerAccount? = nil
        /// Clave propia (flujo de efectivo: la misma cuenta puede salir en dos secciones).
        var key: String? = nil
        var id: String { key ?? account.map(\.id.uuidString) ?? "\(name)-\(style)" }
        /// Peso de la fila en las listas del iPhone y del iPad (el documento del Mac usa el suyo).
        var listWeight: Font.Weight { switch style { case .line: .regular; case .total: .semibold; case .result, .grand: .bold } }
    }

    private struct Block: Identifiable {
        /// `nil`: un resultado suelto (utilidad bruta, ganancia neta), en su propia tarjeta.
        let title: String?
        let lines: [Line]
        var id: String { (title ?? "") + (lines.first?.name ?? "") }
    }

    private func lines(_ rows: [ReportRow], _ previous: [ReportRow]?, trend: Trend?) -> [Line] {
        // Al comparar, también las cuentas que solo tuvieron importe en el periodo anterior (con 0 en el actual): si
        // no, el total anterior no cuadraba con las filas.
        let shown = rows + (previous ?? []).filter { old in !rows.contains { $0.account.id == old.account.id } }
            .map { ReportRow(account: $0.account, amount: 0) }
        return shown.sorted { ($0.account.code, $0.account.name) < ($1.account.code, $1.account.name) }.map { row in
            Line(name: row.account.name, amount: row.amount,
                 previous: previous.map { list in list.first { $0.account.id == row.account.id }?.amount ?? 0 }, trend: trend,
                 account: row.account)
        }
    }

    private var incomeBlocks: [Block] { incomeBlocks(comparing: compare) }

    /// `comparing`: con el periodo anterior en cada fila (el inspector del Mac compara siempre).
    private func incomeBlocks(comparing: Bool) -> [Block] {
        let current = incomeStatement(interval())
        let previous = comparing ? incomeStatement(interval(offset: -1)) : nil
        func total(_ name: String, _ now: Int64, _ before: Int64?, _ trend: Trend, _ style: Line.Style = .total) -> Line {
            Line(name: name, amount: now, previous: before, trend: trend, style: style)
        }
        return [
            Block(title: String(localized: "Ingresos"), lines: lines(current.income, previous?.income, trend: .upIsGood)
                  + [total(String(localized: "Total ingresos"), current.totalIncome, previous?.totalIncome, .upIsGood)]),
            Block(title: String(localized: "Costo de ventas"), lines: lines(current.costOfGoodsSold, previous?.costOfGoodsSold, trend: .downIsGood)
                  + [total(String(localized: "Total costo de ventas"), current.totalCostOfGoodsSold, previous?.totalCostOfGoodsSold, .downIsGood)]),
            Block(title: nil, lines: [total(String(localized: "Utilidad bruta"), current.grossProfit, previous?.grossProfit, .upIsGood, .result)]),
            Block(title: String(localized: "Gastos operativos"), lines: lines(current.expenses, previous?.expenses, trend: .downIsGood)
                  + [total(String(localized: "Total gastos operativos"), current.totalExpenses, previous?.totalExpenses, .downIsGood)]),
            Block(title: nil, lines: [total(String(localized: "Ganancia neta"), current.netIncome, previous?.netIncome, .upIsGood, .grand)]),
        ]
    }

    private var balanceBlocks: [Block] {
        let report = balanceSheetReport
        return [
            Block(title: String(localized: "Activos"), lines: lines(report.assets, nil, trend: nil)
                  + [Line(name: String(localized: "Total activos"), amount: report.totalAssets, style: .total)]),
            Block(title: String(localized: "Pasivos"), lines: lines(report.liabilities, nil, trend: nil)
                  + [Line(name: String(localized: "Total pasivos"), amount: report.totalLiabilities, style: .total)]),
            Block(title: String(localized: "Patrimonio"), lines: lines(report.equity, nil, trend: nil) + [
                Line(name: String(localized: "Resultados de años anteriores"), amount: report.priorYearsEarnings),
                Line(name: String(localized: "Resultado del ejercicio"), amount: report.currentYearEarnings),
                Line(name: String(localized: "Total patrimonio"), amount: report.totalEquity, style: .total),
            ]),
            Block(title: nil, lines: [Line(name: String(localized: "Pasivo + patrimonio"), amount: report.totalLiabilities.saturatingAdding(report.totalEquity),
                                           style: .grand)]),
        ]
    }

    // MARK: Variación

    private func color(for delta: Int64, _ trend: Trend?) -> Color {
        guard let trend, delta != 0 else { return Palette.ink2 }
        return (delta > 0) == (trend == .upIsGood) ? Palette.positive : Palette.negative
    }

    /// «+$1,770.00», «−$360.00» (signo menos tipográfico) o «$0.00».
    private func signedMoney(_ amount: Int64) -> String {
        amount == 0 ? amount.money : (amount > 0 ? "+" : "−") + abs(amount).money
    }

    /// «+12.6%», «−1.8%», «0.0%»; `nil` si el periodo anterior es cero.
    private func percentChange(_ now: Int64, _ before: Int64) -> String? {
        guard before != 0 else { return nil }
        let percent = Double(now.saturatingSubtracting(before)) / Double(before.magnitude) * 100
        let text = abs(percent).formatted(.number.precision(.fractionLength(1)))
        return (percent > 0.05 ? "+" : percent < -0.05 ? "−" : "") + text + "%"
    }

    private func share(_ amount: Int64, of total: Int64) -> String {
        guard total != 0 else { return "—" }
        return (Double(amount) / Double(total) * 100).formatted(.number.precision(.fractionLength(1))) + "%"
    }

    // MARK: - iPhone

    @ViewBuilder
    private var phoneContent: some View {
        Text(subtitle).font(.subheadline).foregroundStyle(Palette.ink2)
            .padding(.bottom, 8)
        // 1.4: apartado para impuestos (canvas «Chirogra 1.4», `Reportes`), arriba de Reportes del iPhone.
        if fixedKind == nil { EstimatedTaxCard(showsTitle: true).padding(.bottom, 16) }
        switch kind {
        case .income: phoneIncome
        case .balance: phoneBalance
        case .trial: phoneTrial
        case .cashFlow: phoneCashFlow
        case .receivables: phoneAging(receivablesReport, empty: String(localized: "No hay facturas pendientes de cobro."))
        case .payables: phoneAging(payablesReport, empty: String(localized: "No hay facturas de proveedores pendientes."))
        case .salesTax: phoneSalesTax
        case .budget: EmptyView()
        }
        if fixedKind == nil { otherReports }
    }

    /// `ReportePyG`: segmentado, comparar, «Ganancia neta» con su gráfica y los grupos de cuentas.
    @ViewBuilder
    private var phoneIncome: some View {
        let current = incomeStatement(interval())
        let previous = incomeStatement(interval(offset: -1))
        phoneStatementControls
        netIncomeCard(current, previous).recorridoObjetivo("reports.result").id("reports.result").padding(.top, 16)
        ForEach(incomeBlocks) { block in phoneBlock(block) }
    }

    /// Mes · Trimestre · Año, el periodo, la base y «Comparar con septiembre» de Resultados y Flujo de efectivo.
    @ViewBuilder
    private var phoneStatementControls: some View {
        periodPicker.recorridoObjetivo("reports.period").id("reports.period").padding(.top, 4)
        phonePeriodNavigator
        phoneBasis
        RowGroup(macBorder: true) {
            Toggle(String(localized: "Comparar con \(previousName)"), isOn: $compare).tint(Palette.green)
                .padding(.horizontal, 16).frame(minHeight: Metrics.target).padding(.vertical, 4)
        }
        .padding(.top, 12)
    }

    private func netIncomeCard(_ current: IncomeStatement, _ previous: IncomeStatement) -> some View {
        let change = compare ? percentChange(current.netIncome, previous.netIncome) : nil
        let margin = current.totalIncome > 0 ? String(localized: "Margen \(current.netIncome * 100 / current.totalIncome)%") : nil
        let note = change.map { String(localized: "\($0) vs. \(previousName)") } ?? margin
        // Como Inicio: ingresos en verde, costos y gastos en rojo, la ganancia en Tinta (repaso visual, build 56).
        let bars: [ComparisonBars.Bar] = [
            .init(title: String(localized: "Ingresos"), current: current.totalIncome, previous: previous.totalIncome, color: Palette.income),
            .init(title: String(localized: "Costos"), current: current.totalCostOfGoodsSold, previous: previous.totalCostOfGoodsSold,
                  color: Palette.expense),
            .init(title: String(localized: "Gastos"), current: current.totalExpenses, previous: previous.totalExpenses, color: Palette.expense),
            .init(title: String(localized: "Ganancia"), current: current.netIncome, previous: previous.netIncome, color: Palette.brand),
        ]
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ganancia neta · \(periodName(offset: 0))").font(.subheadline).foregroundStyle(Palette.ink2)
                Text(current.netIncome.money).font(.amount(36)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.5)
                if let note {
                    Text(note).font(.footnote)
                        .foregroundStyle(change == nil ? Palette.ink2 : color(for: current.netIncome.saturatingSubtracting(previous.netIncome), .upIsGood))
                }
            }
            .accessibilityElement(children: .combine)
            Rectangle().fill(Palette.separator).frame(height: 0.5)
            ComparisonBars(bars: bars, showsPrevious: compare)
                .frame(height: dynamicTypeSize.isAccessibilitySize ? 200 : 150)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(String(localized: "\(periodName(offset: 0)) frente a \(previousName)"))
                .accessibilityValue(bars.map { "\($0.title): \($0.current.money)" + (compare ? ", \(previousName) \($0.previous.money)" : "") }
                    .joined(separator: ". "))
            // El color dice el concepto; la leyenda, el periodo: oscuro el actual, claro el anterior.
            if compare {
                HStack(spacing: 16) {
                    legendDot(periodName(offset: 0), Palette.ink2)
                    legendDot(periodName(offset: -1).sentenceCased, Palette.previousPeriod(Palette.ink2))
                }
                .font(.footnote).foregroundStyle(Palette.ink2)
                .accessibilityHidden(true)
            }
        }
        // Relleno de tarjeta, antes 18 (repaso visual, build 56).
        .padding(Metrics.cardPadding)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    private func legendDot(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 5) { Circle().fill(color).frame(width: 8, height: 8); Text(title) }
    }

    /// Un grupo con encabezado `.footnote` y su tarjeta; los resultados sueltos, en una tarjeta aparte.
    @ViewBuilder
    private func phoneBlock(_ block: Block) -> some View {
        if let title = block.title {
            phoneSectionLabel(title)
        }
        RowGroup(macBorder: true) {
            // Solo el total: el grupo no tuvo movimientos.
            if block.title != nil && block.lines.count == 1 {
                Text("Sin movimientos").foregroundStyle(Palette.ink2)
                    .frame(maxWidth: .infinity, minHeight: Metrics.target, alignment: .leading).padding(.horizontal, 16)
            }
            ForEach(block.lines) { phoneLine($0) }
        }
        .padding(.top, block.title == nil ? 12 : 0)
    }

    private func phoneLine(_ line: Line) -> some View {
        let weight = line.listWeight
        let amountColor = line.style == .grand && kind == .income && line.amount != 0 ? (line.amount > 0 ? Palette.positive : Palette.negative) : Palette.ink
        return AdaptiveRow {
            Text(line.name).fontWeight(weight).foregroundStyle(Palette.ink)
        } trailing: {
            VStack(alignment: dynamicTypeSize.amountAlignment, spacing: 1) {
                Text(line.amount.money).fontWeight(weight).foregroundStyle(amountColor)
                if compare, let previous = line.previous {
                    Text("\(columnTitle(offset: -1, short: true)) \(previous.money)").font(.footnote).foregroundStyle(Palette.ink2)
                }
            }
        }
        .phoneReportRow()
    }

    /// Encabezado de un grupo del iPhone (`.footnote` gris, alineado con el texto de las filas).
    private func phoneSectionLabel(_ text: String) -> some View {
        SectionLabel(text: text).padding(.horizontal, Metrics.gutter).padding(.top, 22).padding(.bottom, 7)
    }

    private static var qaPeriodOffset: Int {
        #if DEBUG
        // `-qa.periodoAtras N`: abre N periodos atrás (solo Debug).
        -UserDefaults.standard.integer(forKey: "qa.periodoAtras")
        #else
        0
        #endif
    }

    /// No es el periodo que contiene hoy: un rango elegido o uno pasado.
    private var isAwayFromCurrent: Bool { period == .custom || periodOffset != 0 }

    /// Vuelve al periodo que contiene hoy (en un rango elegido, al mes).
    private func backToCurrent() {
        if period == .custom { period = .month }
        periodOffset = 0
    }

    /// Cambiar de periodo en el iPhone (H04, decisión del usuario del 13-nov): «‹ Octubre de 2026 ›» bajo Mes ·
    /// Trimestre · Año. Las flechas van de un periodo al anterior o al siguiente (la de la derecha se apaga en el actual);
    /// tocar el nombre abre «Desde / Hasta» para un rango cualquiera, como «Elegir fechas…» del Mac.
    private var phonePeriodNavigator: some View {
        RowGroup(macBorder: true) {
            HStack(spacing: 0) {
                Button { stepPeriod(-1) } label: {
                    Image(systemName: "chevron.left").font(.body.weight(.semibold))
                        .frame(width: Metrics.target, height: Metrics.target)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "Periodo anterior"))
                VStack(spacing: 0) {
                    Button { editingRange = true } label: {
                        HStack(spacing: 6) {
                            Text(period == .custom ? rangeLabel : periodName(offset: 0).sentenceCased)
                                .font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                                .lineLimit(1).minimumScaleFactor(0.8)
                            Image(systemName: "calendar").font(.footnote).foregroundStyle(Palette.brand)
                                .accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: Metrics.target)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(period == .custom ? rangeLabel : periodName(offset: 0))
                    .accessibilityHint(Text("Elige las fechas del periodo"))
                    if isAwayFromCurrent {
                        Button(String(localized: "Volver al actual")) { backToCurrent() }
                            .font(.footnote).foregroundStyle(Palette.brand)
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .contentShape(Rectangle())
                            .padding(.bottom, 4)
                    }
                }
                Button { stepPeriod(1) } label: {
                    Image(systemName: "chevron.right").font(.body.weight(.semibold))
                        .frame(width: Metrics.target, height: Metrics.target)
                        .contentShape(Rectangle())
                }
                .disabled(period != .custom && periodOffset >= 0)
                .accessibilityLabel(String(localized: "Periodo siguiente"))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.brand)
            .padding(.horizontal, 4)
        }
        .padding(.top, 10)
    }

    /// Un periodo atrás o adelante; en un rango elegido, el rango de igual duración.
    private func stepPeriod(_ step: Int) {
        guard period == .custom else { periodOffset = min(0, periodOffset + step); return }
        let next = interval(offset: step)
        customStart = next.start
        customEnd = next.end.addingTimeInterval(-1)
    }

    /// «Devengado | Caja» con su ⓘ, debajo del periodo o de la fecha de corte.
    private var phoneBasis: some View {
        BasisPicker(basis: $basis).recorridoObjetivo("reports.basis").id("reports.basis").padding(.top, 10)
    }

    // MARK: Flujo de efectivo (iPhone)

    /// Secciones del flujo como los bloques de los estados (comparando con el anterior si está activado).
    private var cashFlowBlocks: [Block] { cashFlowBlocks(comparing: compare) }

    private func cashFlowBlocks(comparing: Bool) -> [Block] {
        let current = cashFlowStatement(interval())
        let previous = comparing ? cashFlowStatement(interval(offset: -1)) : nil
        return CashFlowLayout.sections(current, previous: previous).map { section in
            Block(title: section.title, lines: section.lines.map { line in
                Line(name: line.name, amount: line.amount, previous: line.previous, trend: .upIsGood,
                     style: line.style == .line ? .line : line.style == .grand ? .grand : .total, account: line.account, key: line.key)
            })
        }
    }

    /// Cifra grande con la variación del efectivo del periodo y, debajo, el efectivo al inicio y al final.
    private func cashFlowCard(_ report: CashFlowStatement) -> some View {
        phoneFigureCard {
            Text("Variación del efectivo · \(periodName(offset: 0))").font(.subheadline).foregroundStyle(Palette.ink2)
            Text(signedMoney(report.netCashChange)).font(.amount(36)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.5)
            Text("Al inicio \(report.beginningCash.money) · al final \(report.endingCash.money)")
                .font(.footnote).foregroundStyle(Palette.ink2)
            cashStatus(report)
                .padding(.top, 6)
        }
    }

    /// Cifra grande del iPhone en su tarjeta: leyenda, importe y notas, leídos como un solo elemento.
    private func phoneFigureCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Metrics.cardPadding) // antes 18 (repaso visual, build 56)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var phoneCashFlow: some View {
        let report = cashFlowStatement(interval())
        phoneStatementControls
        cashFlowCard(report).padding(.top, 16)
        ForEach(cashFlowBlocks) { phoneBlock($0) }
        Text("Parte de la ganancia neta y quita lo que no movió dinero: lo que te deben, lo que debes, equipo y préstamos.")
            .font(.footnote).foregroundStyle(Palette.ink2).padding(.horizontal, Metrics.gutter).padding(.top, 8)
    }

    /// «Otros reportes» (`ReportePyG`): lista con iconos tipo Ajustes y chevron.
    @ViewBuilder
    private var otherReports: some View {
        SectionHeader(String(localized: "Otros reportes"))
            .padding(.top, 26).padding(.bottom, 8)
        RowGroup(dividerInset: 16 + 30 + 12, macBorder: true) {
            ForEach(Kind.allCases.filter { $0 != .income }) { other in
                NavigationLink { ReportsView(fixedKind: other) } label: {
                    HStack(spacing: 12) {
                        IconTile(systemImage: other.tile.symbol, foreground: other.tile.color)
                        Text(other.fullTitle).foregroundStyle(Palette.ink).frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.chevron)
                            .accessibilityHidden(true)
                    }
                    .padding(.leading, 16).padding(.trailing, 14).padding(.vertical, 6)
                    .frame(minHeight: Metrics.target)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var phoneAsOf: some View {
        RowGroup(macBorder: true) {
            DatePicker("Al", selection: $asOf, in: ...Date.now, displayedComponents: .date)
                .padding(.horizontal, 16).frame(minHeight: Metrics.target).padding(.vertical, 4)
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private var phoneBalance: some View {
        let report = balanceSheetReport
        phoneAsOf
        phoneBasis
        ForEach(balanceBlocks) { phoneBlock($0) }
        balanceStatus(report.isBalanced, text: report.isBalanced ? String(localized: "Activo = Pasivo + Patrimonio")
                      : String(localized: "Diferencia \(report.totalAssets.saturatingSubtracting(report.totalLiabilities).saturatingSubtracting(report.totalEquity).money)"))
            .padding(.horizontal, Metrics.gutter).padding(.top, 8)
    }

    /// «● Cuadra» con el punto del color del sistema y el texto en su color AA, sin fondo.
    private func balanceStatus(_ balanced: Bool, text: String) -> some View {
        HStack(spacing: 6) {
            StatusDot(color: balanced ? Palette.green : Palette.red)
            Text(text)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(balanced ? Palette.positive : Palette.negative)
    }

    /// El flujo de efectivo frente al saldo de caja y bancos.
    private func cashStatus(_ report: CashFlowStatement) -> some View {
        balanceStatus(report.isReconciled, text: report.isReconciled ? String(localized: "Cuadra con caja y bancos")
                      : String(localized: "No cuadra con caja y bancos"))
    }

    @ViewBuilder
    private var phoneTrial: some View {
        let report = trialBalanceReport
        phoneAsOf
        phoneBasis
        phoneSectionLabel(String(localized: "Cuentas"))
        RowGroup(macBorder: true) {
            if report.rows.isEmpty { phoneLine(Line(name: String(localized: "Sin movimientos"), amount: 0)) }
            ForEach(report.rows) { row in
                AdaptiveRow {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.account.name).foregroundStyle(Palette.ink)
                        Text("\(row.account.code) · \(row.account.subtype.title)").font(.footnote).foregroundStyle(Palette.ink2)
                    }
                } trailing: {
                    VStack(alignment: dynamicTypeSize.amountAlignment, spacing: 1) {
                        Text((row.debit == 0 ? row.credit : row.debit).money).foregroundStyle(Palette.ink)
                        Text(row.debit == 0 ? String(localized: "Crédito") : String(localized: "Débito")).font(.footnote).foregroundStyle(Palette.ink2)
                    }
                }
                .phoneReportRow()
            }
        }
        RowGroup(macBorder: true) {
            phoneLine(Line(name: String(localized: "Total débitos"), amount: report.totalDebit, style: .total))
            phoneLine(Line(name: String(localized: "Total créditos"), amount: report.totalCredit, style: .total))
        }
        .padding(.top, 12)
        balanceStatus(report.isBalanced, text: report.isBalanced ? String(localized: "Débitos = créditos")
                      : String(localized: "Diferencia \(abs(report.totalDebit.saturatingSubtracting(report.totalCredit)).money)"))
            .padding(.horizontal, Metrics.gutter).padding(.top, 8)
    }

    private static let bucketTitles: [AgingReport.Bucket: String] = [
        .current: String(localized: "Al día"), .days1to30: "1–30", .days31to60: "31–60", .days61to90: "61–90", .over90: "90+",
    ]

    private static let bucketColors: [AgingReport.Bucket: Color] = [
        .current: Palette.brand, .days1to30: Palette.yellow, .days31to60: Palette.orange, .days61to90: Palette.red, .over90: Palette.red,
    ]

    private func bucketTitle(_ bucket: AgingReport.Bucket) -> String {
        bucket == .current ? Self.bucketTitles[bucket]! : String(localized: "\(Self.bucketTitles[bucket]!) días")
    }

    @ViewBuilder
    private func phoneAging(_ report: AgingReport, empty: String) -> some View {
        phoneAsOf
        phoneSectionLabel(String(localized: "Por antigüedad"))
        RowGroup(macBorder: true) {
            ForEach(AgingReport.Bucket.allCases, id: \.self) { bucket in
                let amount = report.total(for: bucket)
                AdaptiveRow {
                    HStack(spacing: 8) { StatusDot(color: Self.bucketColors[bucket]!); Text(bucketTitle(bucket)) }
                } trailing: {
                    Text(amount.money).foregroundStyle(bucket != .current && amount > 0 ? Palette.negative : Palette.ink)
                }
                .phoneReportRow()
            }
            phoneLine(Line(name: String(localized: "Total abierto"), amount: report.total, style: .total))
        }
        phoneSectionLabel(kind == .receivables ? String(localized: "Clientes") : String(localized: "Proveedores"))
        RowGroup(macBorder: true) {
            if report.rows.isEmpty {
                Text(empty).font(.subheadline).foregroundStyle(Palette.ink2)
                    .frame(maxWidth: .infinity, minHeight: Metrics.target, alignment: .leading).padding(.horizontal, 16)
            }
            ForEach(report.rows) { row in
                let late = row.total.saturatingSubtracting(row.amounts[.current] ?? 0)
                partyLink(row.party) {
                    AdaptiveRow {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.party).foregroundStyle(Palette.ink)
                            Text(late > 0 ? String(localized: "Vencido \(late.money)") : String(localized: "Al día"))
                                .font(.footnote).foregroundStyle(late > 0 ? Palette.negative : Palette.ink2)
                        }
                    } trailing: {
                        Text(row.total.money).foregroundStyle(Palette.ink)
                    }
                    .monospacedDigit()
                    .padding(.horizontal, 16).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: Metrics.target, alignment: .leading)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder
    private var phoneSalesTax: some View {
        let report = salesTaxReport
        periodPicker.padding(.top, 4)
        phonePeriodNavigator
        phoneFigureCard {
            Text("Impuesto cobrado · \(periodName(offset: 0))").font(.subheadline).foregroundStyle(Palette.ink2)
            Text(report.totalTax.money).font(.amount(36)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.5)
            Text("\(report.from.shortDate) – \(report.to.shortDate)").font(.footnote).foregroundStyle(Palette.ink2)
        }
        .padding(.top, 16)
        phoneSectionLabel(String(localized: "Ventas"))
        RowGroup(macBorder: true) {
            phoneLine(Line(name: String(localized: "Gravables"), amount: report.taxableSales))
            phoneLine(Line(name: String(localized: "No gravables"), amount: report.nonTaxableSales))
            phoneLine(Line(name: String(localized: "Exentas (clientes exentos)"), amount: report.exemptSales))
            phoneLine(Line(name: String(localized: "Ventas totales"), amount: report.totalSales, style: .total))
        }
        phoneSectionLabel(String(localized: "Por tasa"))
        RowGroup(macBorder: true) {
            if report.rows.isEmpty {
                Text("Sin impuesto cobrado en el periodo.").foregroundStyle(Palette.ink2)
                    .frame(maxWidth: .infinity, minHeight: Metrics.target, alignment: .leading).padding(.horizontal, 16)
            }
            ForEach(report.rows) { row in
                AdaptiveRow {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(row.name) · \(row.percent.formatted())%").foregroundStyle(Palette.ink)
                        Text("sobre \(row.taxableSales.money)").font(.footnote).foregroundStyle(Palette.ink2)
                    }
                } trailing: {
                    Text(row.tax.money).foregroundStyle(Palette.ink)
                }
                .phoneReportRow()
            }
        }
    }

    // MARK: - iPad y Mac

    @ViewBuilder
    private var wideContent: some View {
        switch kind {
        case .income: wideIncome
        case .balance: wideBalance
        case .trial: wideTrial
        case .cashFlow: wideCashFlow
        case .receivables: wideAging(receivablesReport, party: String(localized: "Cliente"), empty: String(localized: "No hay facturas pendientes de cobro."))
        case .payables: wideAging(payablesReport, party: String(localized: "Proveedor"), empty: String(localized: "No hay facturas de proveedores pendientes."))
        case .salesTax: wideSalesTax(salesTaxReport)
        case .budget: EmptyView()
        }
    }

    /// Subtítulo bajo el título de la barra (en el Mac va en la ventana).
    @ViewBuilder
    private var wideSubtitle: some View {
        if !isMac {
            Text(kind == .income || kind == .cashFlow ? String(localized: "\(rangeTitle) · \(basisText)") : subtitle)
                .font(.subheadline).foregroundStyle(Palette.ink2)
                .padding(.horizontal, 8).padding(.bottom, 16)
        }
    }

    private func kpiRow(_ items: [KPIItem]) -> some View {
        KPIGrid(items: items, large: true).padding(.bottom, 16)
    }

    @ViewBuilder
    private var wideIncome: some View {
        let current = incomeStatement(interval())
        let previous = incomeStatement(interval(offset: -1))
        wideSubtitle
        if isMac {
            kpiRow(incomeKPIs(current, previous))
            statementDocument(title: Kind.income.fullTitle, range: periodRange, blocks: incomeBlocks, columns: incomeColumns)
        } else {
            wideCompareToggle
            statementGroups(blocks: incomeBlocks, columns: incomeColumns).padding(.top, 14)
        }
    }

    /// Flujo de efectivo en iPad y Mac: cajas de cifras por actividad y el estado como documento (Mac) o en grupos (iPad),
    /// con las mismas columnas que el estado de resultados (periodo, anterior, variación y %).
    @ViewBuilder
    private var wideCashFlow: some View {
        let report = cashFlowStatement(interval())
        wideSubtitle
        kpiRow([
            KPIItem(title: String(localized: "Operación"), value: signedMoney(report.operatingTotal),
                    foot: String(localized: "Ganancia neta \(report.netIncome.money)")),
            KPIItem(title: String(localized: "Inversión"), value: signedMoney(report.investingTotal)),
            KPIItem(title: String(localized: "Financiamiento"), value: signedMoney(report.financingTotal)),
            KPIItem(title: String(localized: "Efectivo al final"), value: report.endingCash.money,
                    foot: String(localized: "Variación \(signedMoney(report.netCashChange))"),
                    footColor: report.isReconciled ? Palette.ink2 : Palette.negative),
        ])
        if isMac {
            statementDocument(title: Kind.cashFlow.fullTitle, range: periodRange, blocks: cashFlowBlocks, columns: incomeColumns)
        } else {
            wideCompareToggle
            statementGroups(blocks: cashFlowBlocks, columns: incomeColumns).padding(.top, 14)
        }
        HStack(spacing: 8) {
            cashStatus(report)
            Text("Método indirecto: parte de la ganancia neta y quita lo que no movió dinero.")
                .font(.footnote).foregroundStyle(Palette.ink2)
        }
        .padding(.horizontal, 2).padding(.top, 10)
    }

    /// «Comparar con periodo anterior» de Resultados y Flujo de efectivo en el iPad.
    private var wideCompareToggle: some View {
        RowGroup(macBorder: true) {
            Toggle("Comparar con periodo anterior", isOn: $compare).tint(Palette.green)
                .padding(.horizontal, 16).frame(minHeight: 52)
        }
    }

    private func incomeKPIs(_ current: IncomeStatement, _ previous: IncomeStatement) -> [KPIItem] {
        func change(_ now: Int64, _ before: Int64, _ trend: Trend) -> (String?, Color) {
            guard compare, let percent = percentChange(now, before) else { return (nil, Palette.ink2) }
            return (String(localized: "\(percent) vs. \(previousName)"), color(for: now - before, trend))
        }
        func margin(_ amount: Int64) -> String? {
            current.totalIncome > 0 ? String(localized: "Margen \(amount * 100 / current.totalIncome)%") : nil
        }
        let income = change(current.totalIncome, previous.totalIncome, .upIsGood)
        let expenses = change(current.totalExpenses, previous.totalExpenses, .downIsGood)
        let net = compare ? percentChange(current.netIncome, previous.netIncome) : nil
        return [
            KPIItem(title: String(localized: "Ingresos"), value: current.totalIncome.money, foot: income.0, footColor: income.1),
            KPIItem(title: String(localized: "Utilidad bruta"), value: current.grossProfit.money, foot: margin(current.grossProfit)),
            KPIItem(title: String(localized: "Gastos operativos"), value: current.totalExpenses.money, foot: expenses.0, footColor: expenses.1),
            KPIItem(title: String(localized: "Ganancia neta"), value: current.netIncome.money,
                    foot: [margin(current.netIncome), net].compactMap { $0 }.joined(separator: " · "),
                    footColor: net == nil ? Palette.ink2 : color(for: current.netIncome.saturatingSubtracting(previous.netIncome), .upIsGood)),
        ]
    }

    /// Columna de importes de un estado.
    private struct AmountColumn: Identifiable {
        let title: String
        let width: CGFloat
        let value: (Line) -> (text: String, color: Color)?
        var id: String { title }
    }

    /// Periodo y, al comparar, el anterior, la variación (solo Mac, como `MacPyG`) y el % si caben.
    private var incomeColumns: [AmountColumn] {
        var columns = [AmountColumn(title: columnTitle(offset: 0), width: amountColumn) { (line: Line) in (line.amount.money, Palette.ink) }]
        guard compare else { return columns }
        columns.append(AmountColumn(title: columnTitle(offset: -1), width: amountColumn) { (line: Line) in
            line.previous.map { ($0.money, Palette.ink2) }
        })
        let nameRoom: CGFloat = isMac ? 200 : 180
        if isMac && contentWidth - 48 >= nameRoom + 3 * amountColumn + percentColumn + 40 {
            columns.append(AmountColumn(title: String(localized: "Variación"), width: amountColumn) { (line: Line) in
                line.previous.map { (signedMoney(line.amount.saturatingSubtracting($0)), color(for: line.amount.saturatingSubtracting($0), line.trend)) }
            })
        }
        if contentWidth - (isMac ? 48 : 32) >= nameRoom + columns.reduce(0) { $0 + $1.width + 8 } + percentColumn + 8 {
            columns.append(AmountColumn(title: "%", width: percentColumn) { (line: Line) in
                line.previous.map { (percentChange(line.amount, $0) ?? "—", color(for: line.amount.saturatingSubtracting($0), line.trend)) }
            })
        }
        return columns
    }

    /// «Cuenta» y los títulos de las columnas de importes.
    private func columnHeader(_ columns: [AmountColumn]) -> some View {
        HStack(spacing: 0) {
            Text("Cuenta").frame(maxWidth: .infinity, alignment: .leading)
            ForEach(columns) { Text($0.title).lineLimit(1).frame(width: $0.width, alignment: .trailing).padding(.leading, 8) }
        }
    }

    /// `iPadPyG`: cabecera de columnas fuera de las tarjetas y cada grupo con su encabezado y su celda de radio 24.
    private func statementGroups(blocks: [Block], columns: [AmountColumn]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            columnHeader(columns)
            .font(.footnote).foregroundStyle(Palette.ink2)
            .padding(.horizontal, 16).padding(.bottom, 2)
            .accessibilityHidden(true)
            ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                if let title = block.title {
                    // Más aire antes de cada sección que dentro de ella: el título iba casi pegado a la tarjeta de arriba
                    // (pedido del usuario, 21-nov).
                    SectionLabel(text: title).padding(.horizontal, 16).padding(.top, index == 0 ? 10 : 30).padding(.bottom, 8)
                } else {
                    Color.clear.frame(height: 18)
                }
                RowGroup(macBorder: true) {
                    ForEach(block.lines) { line in
                        let weight = line.listWeight
                        HStack(spacing: 0) {
                            Text(line.name).fontWeight(weight).foregroundStyle(Palette.ink).lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            ForEach(columns) { column in
                                let value = column.value(line)
                                Text(value?.text ?? "").fontWeight(column.title == columns.first?.title ? weight : .regular)
                                    .foregroundStyle(value?.color ?? Palette.ink2)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                    .frame(width: column.width, alignment: .trailing)
                                    .padding(.leading, 8)
                            }
                        }
                        .monospacedDigit()
                        .padding(.horizontal, 16).padding(.vertical, 6)
                        .frame(minHeight: Metrics.target)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    /// `MacPyG` / `MacBalance`: el estado como documento, con cabecera centrada, secciones sangradas, línea sobre los
    /// totales y doble subrayado en el resultado.
    private func statementDocument(title: String, range: String, blocks: [Block], columns: [AmountColumn]) -> some View {
        // Fila elegida para el inspector (solo Mac): rellena de Tinta, como la de una tabla.
        let picked = macPickedKey
        return VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 2) {
                Text(companyName).font(.headline)
                Text(title).font(.title3.weight(.bold))
                Text(range).font(.subheadline).foregroundStyle(Palette.ink2)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 18)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            columnHeader(columns)
            .font(.label).foregroundStyle(Palette.ink2)
            .padding(.horizontal, 8)
            .frame(minHeight: 26)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.separator).frame(height: 0.5) }
            .accessibilityHidden(true)

            ForEach(blocks) { block in
                if let title = block.title {
                    Text(title).fontWeight(.semibold).padding(.horizontal, 8).frame(minHeight: 28).padding(.top, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                        #if os(macOS)
                        // El encabezado elige el total de su sección (canvas `MacPyG`: la sección con su total).
                        .contentShape(Rectangle())
                        .onTapGesture { if let total = block.lines.last { macPick = total.id } }
                        #endif
                }
                ForEach(block.lines) { line in
                    documentLine(line, columns: columns, inSection: block.title != nil, selected: line.id == picked)
                }
            }
        }
        .monospacedDigit()
        .padding(24)
        .frame(maxWidth: 860)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.separator, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
        .frame(maxWidth: .infinity)
    }

    private func documentLine(_ line: Line, columns: [AmountColumn], inSection: Bool, selected: Bool = false) -> some View {
        let weight: Font.Weight = switch line.style { case .line: .regular; case .total, .result: .semibold; case .grand: .bold }
        let indent: CGFloat = !inSection ? 0 : line.style == .line ? 36 : 18
        let ruled = line.style != .line
        let rule = selected ? Palette.onBrandFill.opacity(0.7) : Palette.ink2
        return HStack(spacing: 0) {
            Text(line.name).lineLimit(1).padding(.leading, indent).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(columns) { column in
                let value = column.value(line)
                Text(value?.text ?? "").foregroundStyle(selected ? Palette.onBrandFill : value?.color ?? Palette.ink2)
                    .fontWeight(column.title == columns.first?.title ? weight : .regular)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.vertical, 4)
                    .frame(width: column.width, alignment: .trailing)
                    .padding(.leading, 8)
                    .overlay(alignment: .top) { if ruled { Rectangle().fill(rule).frame(height: 0.5).padding(.leading, 8) } }
                    .overlay(alignment: .bottom) {
                        if line.style == .grand {
                            VStack(spacing: 1.5) { Rectangle().frame(height: 0.75); Rectangle().frame(height: 0.75) }
                                .foregroundStyle(rule).padding(.leading, 8)
                        }
                    }
            }
        }
        .fontWeight(weight)
        .foregroundStyle(selected ? Palette.onBrandFill : Palette.ink)
        .padding(.horizontal, 8)
        .frame(minHeight: line.style == .line ? 24 : 28)
        .background(selected ? Palette.brandFill : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .padding(.top, line.style == .result || line.style == .grand ? 6 : 0)
        #if os(macOS)
        .contentShape(Rectangle())
        .onTapGesture { macPick = line.id }
        #endif
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : isMac ? .isButton : [])
    }

    // MARK: Balance general

    @ViewBuilder
    private var wideBalance: some View {
        let report = balanceSheetReport
        let difference = report.totalAssets.saturatingSubtracting(report.totalLiabilities).saturatingSubtracting(report.totalEquity)
        wideSubtitle
        kpiRow([KPIItem(title: String(localized: "Activos"), value: report.totalAssets.money),
                KPIItem(title: String(localized: "Pasivos"), value: report.totalLiabilities.money),
                KPIItem(title: String(localized: "Patrimonio"), value: report.totalEquity.money)])
        HStack(spacing: 8) {
            Image(systemName: report.isBalanced ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(report.isBalanced ? Palette.green : Palette.red).accessibilityHidden(true)
            Text("Activo \(report.totalAssets.money) = Pasivo \(report.totalLiabilities.money) + Patrimonio \(report.totalEquity.money)")
                .foregroundStyle(Palette.ink)
            Text(report.isBalanced ? String(localized: "Cuadra") : String(localized: "Diferencia \(difference.money)"))
                .fontWeight(.semibold).foregroundStyle(report.isBalanced ? Palette.positive : Palette.negative)
        }
        .font(.subheadline).monospacedDigit()
        .padding(.horizontal, 2).padding(.bottom, 14)
        .accessibilityElement(children: .combine)
        let columns = [
            AmountColumn(title: asOf.shortDate, width: amountColumn + 10) { (line: Line) in (line.amount.money, Palette.ink) },
            AmountColumn(title: String(localized: "% del total"), width: percentColumn + 20) { (line: Line) in
                (share(line.amount, of: report.totalAssets), Palette.ink2)
            },
        ]
        if isMac {
            statementDocument(title: Kind.balance.fullTitle, range: asOfRange, blocks: balanceBlocks, columns: columns)
        } else {
            statementGroups(blocks: balanceBlocks, columns: columns)
        }
    }

    // MARK: Balanza de comprobación

    @ViewBuilder
    private var wideTrial: some View {
        let report = trialBalanceReport
        let difference = abs(report.totalDebit.saturatingSubtracting(report.totalCredit))
        let picked = macPickedKey
        wideSubtitle
        TableCard {
            Text("Número").frame(width: 60, alignment: .leading)
            Text("Cuenta").frame(maxWidth: .infinity, alignment: .leading)
            Text("Tipo").frame(width: 150, alignment: .leading)
            Text("Débito").amountColumn(amountColumn)
            Text("Crédito").amountColumn(amountColumn)
        } rows: {
            ForEach(Array(report.rows.enumerated()), id: \.element.id) { index, row in
                pickableRow(row.account.id.uuidString, index: index, picked: picked) {
                    ReportCellText(text: row.account.code).frame(width: 60, alignment: .leading)
                    Text(row.account.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    ReportCellText(text: row.account.subtype.title).lineLimit(1).frame(width: 150, alignment: .leading)
                    Text(row.debit == 0 ? "" : row.debit.money).amountColumn(amountColumn)
                    Text(row.credit == 0 ? "" : row.credit.money).amountColumn(amountColumn)
                }
            }
            TableRow {
                Color.clear.frame(width: 60, height: 1)
                Text("Totales").frame(maxWidth: .infinity, alignment: .leading)
                balanceStatus(report.isBalanced, text: report.isBalanced ? String(localized: "Cuadra") : String(localized: "Diferencia \(difference.money)"))
                    .frame(width: 150, alignment: .leading)
                doubleRuled(report.totalDebit.money).amountColumn(amountColumn)
                doubleRuled(report.totalCredit.money).amountColumn(amountColumn)
            }
            .fontWeight(.semibold)
        }
        Text("Los saldos deudores van en Débito y los acreedores en Crédito.")
            .font(.footnote).foregroundStyle(Palette.ink2).padding(.horizontal, 2).padding(.top, 8)
    }

    /// Fila de tabla: en el Mac se elige con un clic para verla en el inspector (`MacReportRow`); en el iPad, la de
    /// siempre.
    @ViewBuilder
    private func pickableRow<Content: View>(_ key: String, index: Int, picked: String?, @ViewBuilder content: () -> Content) -> some View {
        #if os(macOS)
        MacReportRow(isSelected: key == picked, zebra: !index.isMultiple(of: 2), select: { macPick = key }) { content() }
        #else
        TableRow { content() }.zebra(index)
        #endif
    }

    /// Clave de la fila elegida en el Mac; `nil` en iPhone e iPad, donde no se elige.
    private var macPickedKey: String? {
        #if os(macOS)
        macSelectedKey
        #else
        nil
        #endif
    }

    /// Importe de un total con doble subrayado.
    private func doubleRuled(_ text: String) -> some View {
        Text(text)
            .padding(.bottom, 3)
            .overlay(alignment: .bottom) {
                VStack(spacing: 1.5) { Rectangle().frame(height: 0.75); Rectangle().frame(height: 0.75) }.foregroundStyle(Palette.ink2)
            }
    }

    // MARK: Antigüedad

    @ViewBuilder
    private func wideAging(_ report: AgingReport, party: String, empty: String) -> some View {
        let grand = report.total
        let picked = macPickedKey
        // En la columna de lectura del iPad (820 pt): tramos más estrechos, para que el nombre del cliente no se corte
        // («Mirador H…»), y las seis cajas en una fila (con `adaptive` quedaban cinco y una sola debajo).
        let bucketColumn = readableWidth == nil ? bucketColumn : bucketColumn * 0.8
        let boxes = readableWidth == nil ? [GridItem(.adaptive(minimum: isMac ? 130 : 150), spacing: 12)]
            : Array(repeating: GridItem(.flexible(), spacing: 12), count: contentWidth >= 6 * 118 + 60 ? 6 : 3)
        wideSubtitle
        LazyVGrid(columns: boxes, spacing: 12) {
            bucketBox(String(localized: "Total abierto"), grand, share: grand == 0 ? 0 : 1, bar: Palette.gray, late: false,
                      foot: kind == .receivables ? String(localized: "\(report.rows.count) clientes") : String(localized: "\(report.rows.count) proveedores"))
            ForEach(AgingReport.Bucket.allCases, id: \.self) { bucket in
                let amount = report.total(for: bucket)
                let part = grand == 0 ? 0 : Double(amount) / Double(grand)
                bucketBox(bucketTitle(bucket), amount, share: part, bar: Self.bucketColors[bucket]!, late: bucket != .current && amount > 0,
                          foot: String(localized: "\(Int((part * 100).rounded()))% del total"))
            }
        }
        .padding(.bottom, 16)
        TableCard {
            Text(party).frame(maxWidth: .infinity, alignment: .leading)
            ForEach(AgingReport.Bucket.allCases, id: \.self) { bucket in
                Text(Self.bucketTitles[bucket]!).amountColumn(bucketColumn)
            }
            Text("Total").amountColumn(bucketColumn + 8)
        } rows: {
            ForEach(Array(report.rows.enumerated()), id: \.element.id) { index, row in
                pickableRow("party:\(row.party)", index: index, picked: picked) {
                    // En el Mac la fila se elige (la ficha se abre desde el inspector); en el iPad, el nombre la abre.
                    #if os(macOS)
                    Text(row.party).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    #else
                    partyLink(row.party) { Text(row.party).lineLimit(1) }.frame(maxWidth: .infinity, alignment: .leading)
                    #endif
                    ForEach(AgingReport.Bucket.allCases, id: \.self) { bucket in
                        let amount = row.amounts[bucket] ?? 0
                        ReportCellText(text: amount == 0 ? "—" : amount.money,
                                       color: amount == 0 ? Palette.ink2 : bucket == .current ? Palette.ink : Palette.negative)
                            .amountColumn(bucketColumn)
                    }
                    Text(row.total.money).fontWeight(.semibold).amountColumn(bucketColumn + 8)
                }
            }
            if report.rows.isEmpty {
                Text(empty).font(.subheadline).foregroundStyle(Palette.ink2).frame(maxWidth: .infinity).padding(.vertical, 24)
            }
            TableRow {
                Text("Total").frame(maxWidth: .infinity, alignment: .leading)
                ForEach(AgingReport.Bucket.allCases, id: \.self) { bucket in
                    let amount = report.total(for: bucket)
                    Text(amount == 0 ? "—" : amount.money)
                        .foregroundStyle(amount == 0 ? Palette.ink2 : bucket == .current ? Palette.ink : Palette.negative)
                        .amountColumn(bucketColumn)
                }
                doubleRuled(grand.money).amountColumn(bucketColumn + 8)
            }
            .fontWeight(.semibold)
        }
        Text("Columnas en días después del vencimiento.")
            .font(.footnote).foregroundStyle(Palette.ink2).padding(.horizontal, 2).padding(.top, 8)
    }

    /// Caja de un tramo (`MacAntigCobrar`): etiqueta, importe (rojo si está vencido), barra y porcentaje.
    private func bucketBox(_ title: String, _ amount: Int64, share: Double, bar: Color, late: Bool, foot: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.label).foregroundStyle(Palette.ink2).lineLimit(1)
            Text(amount.money).font(.amount(20)).foregroundStyle(late ? Palette.negative : Palette.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
            Capsule().fill(Palette.surface2).frame(height: 4)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in Capsule().fill(bar).frame(width: proxy.size.width * share) }
                }
                .accessibilityHidden(true)
            Text(foot).font(.footnote).foregroundStyle(Palette.ink2).lineLimit(1)
        }
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }

    /// Nombre enlazado a la ficha del cliente o del proveedor.
    @ViewBuilder
    private func partyLink<Label: View>(_ name: String, @ViewBuilder label: () -> Label) -> some View {
        if kind == .receivables, let customer = customers.first(where: { $0.name == name }) {
            NavigationLink { CustomerDetailView(customer: customer) } label: { label() }.buttonStyle(.plain)
        } else if kind == .payables, let vendor = vendors.first(where: { $0.name == name }) {
            NavigationLink { VendorDetailView(vendor: vendor) } label: { label() }.buttonStyle(.plain)
        } else {
            label()
        }
    }

    // MARK: Sales tax

    private struct AgencyRow: Identifiable {
        let id: UUID?
        let name: String
        let rates: String
        let rateMillionths: Int64
        let taxableSales: Int64
        let collected: Int64
        let paid: Int64
        /// Tasas de la agencia (estatal, ciudad, transporte…) para desglosar la combinada.
        let components: [SalesTaxSummary.RateRow]
        var balance: Int64 { collected.saturatingSubtracting(paid) }
        /// Clave de la fila para el inspector del Mac.
        var key: String { "agency:\(id?.uuidString ?? "none")" }
    }

    /// Pagos de sales tax de la declaración del trimestre: los que se registran en el trimestre siguiente, que es
    /// cuando se declara (`MacSalesTax`: el T3 se pagó el 20 oct). Por agencia (`nil` sin agencia).
    private func taxPayments(for quarter: DateInterval) -> [(agency: UUID?, date: Date, amount: Int64)] {
        let next = Period.quarter.interval(offset: taxQuarter + 1)
        return entries.filter { $0.status == .posted && $0.sourceRaw == EntrySource.salesTaxPayment.rawValue && next.contains($0.date) && $0.date >= quarter.end }
            .map { entry in (entry.sourceDocumentID, entry.date, (entry.lines ?? []).reduce(Int64(0)) { $0.saturatingAdding($1.ledgerDebit) }) }
    }

    /// Una fila por agencia: suma de sus tasas, base gravable, cobrado, pagado y saldo.
    private func agencyRows(_ summary: SalesTaxSummary, payments: [(agency: UUID?, date: Date, amount: Int64)]) -> [AgencyRow] {
        let agencyOf = Dictionary(taxRates.map { ($0.id, $0.agency) }, uniquingKeysWith: { first, _ in first })
        var order: [UUID?] = []
        var grouped: [UUID?: [SalesTaxSummary.RateRow]] = [:]
        for row in summary.rows {
            let agency = row.rateID.flatMap { agencyOf[$0] ?? nil }
            if grouped[agency?.id] == nil { order.append(agency?.id) }
            grouped[agency?.id, default: []].append(row)
        }
        for payment in payments where grouped[payment.agency] == nil {
            order.append(payment.agency)
            grouped[payment.agency] = []
        }
        let names = Dictionary(taxRates.compactMap { $0.agency }.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return order.map { id in
            let rows = grouped[id] ?? []
            return AgencyRow(id: id, name: id.flatMap { names[$0] } ?? String(localized: "Sin agencia"),
                             rates: rows.map(\.name).joined(separator: " · "),
                             rateMillionths: rows.reduce(0) { $0 + $1.rateMillionths },
                             taxableSales: rows.map(\.taxableSales).max() ?? 0,
                             collected: rows.reduce(Int64(0)) { $0.saturatingAdding($1.tax) },
                             paid: payments.filter { $0.agency == id }.reduce(Int64(0)) { $0.saturatingAdding($1.amount) },
                             components: rows)
        }
    }

    private func quarterTitle(_ offset: Int) -> String {
        quarterTitle(of: Period.quarter.interval(offset: offset).start)
    }

    /// «T4 2026»: el trimestre que empieza en `start`.
    private func quarterTitle(of start: Date) -> String {
        String(localized: "T\(quarterNumber(start)) \(start.formatted(.appDateTime.year()))")
    }

    private var quarterPicker: some View {
        Picker("Trimestre", selection: $taxQuarter) {
            ForEach([-3, -2, -1, 0], id: \.self) { Text(quarterTitle($0)).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .fixedSize()
    }

    private func percent(_ millionths: Int64) -> String {
        (Decimal(millionths) / 10_000).formatted(.number.precision(.fractionLength(2))) + "%"
    }

    /// `MacSalesTax`: ventas gravables, cobrado, pagado y saldo del trimestre, y la tabla por jurisdicción.
    @ViewBuilder
    private func wideSalesTax(_ summary: SalesTaxSummary) -> some View {
        let quarter = Period.quarter.interval(offset: taxQuarter)
        let payments = taxPayments(for: quarter)
        let rows = agencyRows(summary, payments: payments)
        let paid = payments.reduce(Int64(0)) { $0.saturatingAdding($1.amount) }
        let balance = summary.totalTax.saturatingSubtracting(paid)
        let lastPayment = payments.map(\.date).max()
        let combined = rows.reduce(0) { $0 + $1.rateMillionths }
        let settled = balance <= 0 && summary.totalTax > 0
        let picked = macPickedKey
        wideSubtitle
        kpiRow([
            KPIItem(title: String(localized: "Ventas gravables"), value: summary.taxableSales.money,
                    foot: String(localized: "Exentas \(summary.exemptSales.money)")),
            KPIItem(title: String(localized: "Impuesto cobrado"), value: summary.totalTax.money,
                    foot: combined > 0 ? String(localized: "Tasa combinada \(percent(combined))") : nil),
            KPIItem(title: String(localized: "Pagado"), value: paid.money,
                    foot: lastPayment.map { String(localized: "Pagado el \($0.shortDate)") } ?? String(localized: "Sin pagos registrados")),
            KPIItem(title: String(localized: "Saldo"), value: balance.money,
                    foot: settled ? String(localized: "Trimestre saldado") : String(localized: "Pendiente de pagar"),
                    footColor: settled ? Palette.positive : balance > 0 ? Palette.warning : Palette.ink2),
        ])
        HStack(alignment: .firstTextBaseline) {
            Text("Por jurisdicción").font(.cardTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Text(quarterTitle(taxQuarter)).font(.subheadline).foregroundStyle(Palette.ink2)
        }
        .padding(.horizontal, 2).padding(.bottom, 6)
        // En la columna de lectura del iPad, cifras más juntas: «Texas Comptroller · combined rate» se cortaba.
        let wideAmount = readableWidth == nil ? amountColumn + 20 : amountColumn
        let narrowAmount = readableWidth == nil ? amountColumn - 10 : amountColumn - 24
        TableCard {
            Text("Jurisdicción").frame(maxWidth: .infinity, alignment: .leading)
            Text("Tasa").frame(width: 64, alignment: .trailing)
            Text("Ventas gravables").amountColumn(wideAmount)
            Text("Cobrado").amountColumn(narrowAmount)
            Text("Pagado").amountColumn(narrowAmount)
            Text("Saldo").amountColumn(narrowAmount)
        } rows: {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                pickableRow(row.key, index: index, picked: picked) {
                    Text(row.components.count > 1 ? String(localized: "\(row.name) · tasa combinada") : [row.name, row.rates].filter { !$0.isEmpty }.joined(separator: " · "))
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    Text(percent(row.rateMillionths)).frame(width: 64, alignment: .trailing)
                    Text(row.taxableSales.money).amountColumn(wideAmount)
                    Text(row.collected.money).amountColumn(narrowAmount)
                    Text(row.paid.money).amountColumn(narrowAmount)
                    Text(row.balance.money).fontWeight(.semibold).amountColumn(narrowAmount)
                }
                // Desglose por jurisdicción de la tasa combinada; lo pagado se registra por agencia.
                if row.components.count > 1 {
                    ForEach(row.components) { component in
                        TableRow {
                            Text(component.name).foregroundStyle(Palette.ink2).lineLimit(1).padding(.leading, 16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(percent(component.rateMillionths)).foregroundStyle(Palette.ink2).frame(width: 64, alignment: .trailing)
                            Text(component.taxableSales.money).foregroundStyle(Palette.ink2).amountColumn(wideAmount)
                            Text(component.tax.money).foregroundStyle(Palette.ink2).amountColumn(narrowAmount)
                            Text("—").foregroundStyle(Palette.ink2).amountColumn(narrowAmount)
                            Text("—").foregroundStyle(Palette.ink2).amountColumn(narrowAmount)
                        }
                    }
                }
            }
            if rows.isEmpty {
                Text("Sin impuesto cobrado en el periodo.").font(.subheadline).foregroundStyle(Palette.ink2)
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
            }
            TableRow {
                Text("Total · tasa combinada").frame(maxWidth: .infinity, alignment: .leading)
                Text(percent(combined)).frame(width: 64, alignment: .trailing)
                Text(summary.taxableSales.money).amountColumn(wideAmount)
                Text(summary.totalTax.money).amountColumn(narrowAmount)
                Text(paid.money).amountColumn(narrowAmount)
                doubleRuled(balance.money).amountColumn(narrowAmount)
            }
            .fontWeight(.semibold)
        }
        Text("Cuentan como pagados los pagos registrados en el trimestre siguiente, cuando se presenta la declaración. Las tasas y las agencias se configuran en Impuestos.")
            .font(.footnote).foregroundStyle(Palette.ink2).padding(.horizontal, 2).padding(.top, 8)
    }

    // MARK: - Inspector del Mac

    #if os(macOS)
    /// Filas que se pueden elegir, en el orden del reporte (la primera es la elegida si no hay otra).
    private var macRowKeys: [String] {
        switch kind {
        case .income, .balance, .cashFlow: macStatementLines.map(\.id)
        case .trial: trialBalanceReport.rows.map(\.account.id.uuidString)
        case .receivables: receivablesReport.rows.map { "party:\($0.party)" }
        case .payables: payablesReport.rows.map { "party:\($0.party)" }
        case .salesTax: salesTaxQuarterRows.map(\.key)
        case .budget: []
        }
    }

    /// Lo elegido o, sin elegir (o si ya no está en el reporte), la primera fila, como el canvas.
    private var macSelectedKey: String? {
        let keys = macRowKeys
        if let macPick, keys.contains(macPick) { return macPick }
        return keys.first
    }

    private var macPlaceholder: String {
        switch kind {
        case .income, .balance, .cashFlow, .budget: String(localized: "El reporte no tiene movimientos todavía.")
        case .trial: String(localized: "No hay cuentas con movimiento al corte.")
        case .receivables: String(localized: "No hay facturas pendientes de cobro.")
        case .payables: String(localized: "No hay facturas de proveedores pendientes.")
        case .salesTax: String(localized: "Sin impuesto cobrado en el periodo.")
        }
    }

    private var macInspectorTitle: String {
        guard let key = macSelectedKey else { return kind.fullTitle }
        switch kind {
        case .income, .balance, .cashFlow: return macStatementLines.first { $0.id == key }?.name ?? kind.fullTitle
        case .trial: return trialBalanceReport.rows.first { $0.account.id.uuidString == key }?.account.name ?? kind.fullTitle
        case .budget: return kind.fullTitle
        case .receivables, .payables: return String(key.dropFirst("party:".count))
        case .salesTax: return salesTaxQuarterRows.first { $0.key == key }?.name ?? kind.fullTitle
        }
    }

    /// Filas de los estados (resultados, balance y flujo) como las ve el inspector: comparando siempre.
    private var macStatementLines: [Line] {
        switch kind {
        case .income: incomeBlocks(comparing: true).flatMap(\.lines)
        case .balance: balanceBlocks.flatMap(\.lines)
        case .cashFlow: cashFlowBlocks(comparing: true).flatMap(\.lines)
        case .trial, .receivables, .payables, .salesTax, .budget: []
        }
    }

    /// «Ver en el libro mayor» de la cuenta del libro de una fila del reporte, si la tiene.
    @ViewBuilder
    private func ledgerButton(_ id: UUID?) -> some View {
        if let account = id.flatMap({ id in accounts.first { $0.id == id } }) {
            Button("Ver en el libro mayor") { openedAccount = account }.buttonStyle(.primary)
        }
    }

    /// «Cuenta», «Total de sección», «Subtotal» (utilidad bruta), «Resultado» (los del ejercicio en el balance) o el del
    /// total final.
    private func lineKindTitle(_ line: Line, grand: String) -> String {
        if line.account != nil { return String(localized: "Cuenta") }
        switch line.style {
        case .line: return String(localized: "Resultado")
        case .result: return String(localized: "Subtotal")
        case .total: return String(localized: "Total de sección")
        case .grand: return grand
        }
    }

    private func natureTitle(_ balance: NormalBalance) -> String {
        balance == .debit ? String(localized: "Deudora") : String(localized: "Acreedora")
    }

    @ViewBuilder
    private var macInspector: some View {
        if let key = macSelectedKey {
            switch kind {
            case .income: incomeInspector(key)
            case .balance: balanceInspector(key)
            case .trial: trialInspector(key)
            case .cashFlow: cashFlowInspector(key)
            case .receivables: agingInspector(key, report: receivablesReport)
            case .payables: agingInspector(key, report: payablesReport)
            case .salesTax: salesTaxInspector(key)
            case .budget: EmptyView()
            }
        }
    }

    @ViewBuilder
    private var macInspectorActions: some View {
        if let key = macSelectedKey {
            switch kind {
            case .income, .balance:
                ledgerButton(macStatementLines.first { $0.id == key }?.account?.id)
            case .cashFlow:
                ledgerButton(macStatementLines.first { $0.id == key }?.account?.id)
                Button("Exportar para mi contador…") { exportingPackage = true }.buttonStyle(.secondary)
            case .budget:
                EmptyView()
            case .trial:
                ledgerButton(UUID(uuidString: key))
                SectionLink(item: .accounting(.chart)) { ChartOfAccountsView() } label: { Text("Plan de cuentas") }
                    .buttonStyle(.secondary)
            case .receivables:
                let name = String(key.dropFirst("party:".count))
                if let customer = customers.first(where: { $0.name == name }) {
                    ShareLink(item: reminderText(customer), subject: Text("Recordatorio de pago")) { Text("Enviar recordatorio") }
                        .buttonStyle(.primary)
                    Button("Abrir ficha") { openedCustomer = customer }.buttonStyle(.secondary)
                }
            case .payables:
                let name = String(key.dropFirst("party:".count))
                SectionLink(item: .expenses(.bills)) { ExpensesView(fixedSegment: .bills) } label: { Text("Registrar pago") }
                    .buttonStyle(.primary)
                if let vendor = vendors.first(where: { $0.name == name }) {
                    Button("Abrir ficha") { openedVendor = vendor }.buttonStyle(.secondary)
                }
            case .salesTax:
                if let row = salesTaxQuarterRows.first(where: { $0.key == key }) {
                    Button("Registrar pago…") { payingAgency = row }
                        .buttonStyle(.primary)
                        .disabled(row.balance <= 0)
                }
                SectionLink(item: .taxes(.salesTax)) { TaxesView() } label: { Text("Ver tasas") }
                    .buttonStyle(.secondary)
            }
        }
    }

    /// Mismo texto que el recordatorio de la ficha del cliente.
    private func reminderText(_ customer: Customer) -> String {
        let overdue = (customer.invoices ?? []).filter { $0.isOpen && $0.daysOverdue() != nil }.reduce(Int64(0)) { $0.saturatingAdding($1.balanceDue) }
        return overdue > 0
            ? String(localized: "Hola, \(customer.name): tienes \(overdue.money) vencido con nosotros. ¿Nos ayudas con el pago? ¡Gracias!")
            : String(localized: "Hola, \(customer.name): te recordamos que tienes \(customer.openBalance.money) pendiente de pago. ¡Gracias!")
    }

    /// `MacPyG`: la fila con el periodo, su variación frente al anterior, la comparación y su peso en los ingresos.
    @ViewBuilder
    private func incomeInspector(_ key: String) -> some View {
        if let line = macStatementLines.first(where: { $0.id == key }) {
            let previous = line.previous ?? 0
            let delta = line.amount.saturatingSubtracting(previous)
            let percent = percentChange(line.amount, previous)
            let totalIncome = incomeStatement(interval()).totalIncome
            let kindTitle = lineKindTitle(line, grand: String(localized: "Resultado"))
            MacReportFigure(caption: "\(kindTitle) · \(periodName(offset: 0))", amount: line.amount.money) {
                Text(percent.map { String(localized: "\(signedMoney(delta)) (\($0)) vs. \(previousName)") }
                     ?? String(localized: "\(signedMoney(delta)) vs. \(previousName)"))
                    .foregroundStyle(color(for: delta, line.trend))
            }
            MacInspectorSection(title: String(localized: "Comparación")) {
                comparisonRows(line, barColor: line.style == .result || line.style == .grand ? Palette.brand
                               : line.trend == .downIsGood ? Palette.expense : Palette.income)
                MacInspectorRow(String(localized: "Porcentaje"), value: percent ?? "—", color: color(for: delta, line.trend))
            }
            MacInspectorSection(title: String(localized: "Proporción")) {
                MacInspectorRow(String(localized: "De los ingresos totales"), value: share(line.amount, of: totalIncome))
            }
            Text("Haz clic en una fila del reporte para ver su detalle aquí.")
                .font(.subheadline).foregroundStyle(Palette.ink2)
        }
    }

    /// Barras, periodo, anterior y variación de una fila de resultados o del flujo (en el flujo todas suben bien).
    @ViewBuilder
    private func comparisonRows(_ line: Line, barColor: Color = Palette.brand) -> some View {
        let previous = line.previous ?? 0
        let delta = line.amount.saturatingSubtracting(previous)
        MacCompareBars(current: (columnTitle(offset: 0), line.amount), previous: (columnTitle(offset: -1), previous), color: barColor)
            .padding(.vertical, 6)
        MacInspectorRow(columnTitle(offset: 0), value: line.amount.money)
        MacInspectorRow(columnTitle(offset: -1), value: previous.money)
        MacInspectorRow(String(localized: "Variación"), value: signedMoney(delta), color: color(for: delta, line.trend))
    }

    /// Flujo de efectivo: la fila en el periodo frente al anterior y qué significa.
    @ViewBuilder
    private func cashFlowInspector(_ key: String) -> some View {
        if let line = macStatementLines.first(where: { $0.id == key }) {
            MacReportFigure(caption: "\(lineKindTitle(line, grand: String(localized: "Resultado"))) · \(periodName(offset: 0))",
                            amount: line.amount.money) {
                Text(line.amount >= 0 ? String(localized: "Entra dinero") : String(localized: "Sale dinero"))
                    .foregroundStyle(Palette.ink2)
            }
            MacInspectorSection(title: String(localized: "Comparación")) { comparisonRows(line) }
            MacInspectorSection(title: String(localized: "Base")) {
                MacInspectorRow(String(localized: "Base contable"), value: basis.title)
            }
            Text(CashFlowLayout.explanation(for: key))
                .font(.subheadline).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// `MacBalance`: la fila al corte, su peso, sus datos y la composición del balance.
    @ViewBuilder
    private func balanceInspector(_ key: String) -> some View {
        let report = balanceSheetReport
        let blocks = balanceBlocks
        if let block = blocks.first(where: { $0.lines.contains { $0.id == key } }),
           let line = block.lines.first(where: { $0.id == key }) {
            let inAssets = block.title == String(localized: "Activos")
            let base = inAssets ? report.totalAssets : report.totalLiabilities.saturatingAdding(report.totalEquity)
            let kindTitle = lineKindTitle(line, grand: String(localized: "Total"))
            MacReportFigure(caption: String(localized: "\(kindTitle) · al \(asOf.shortDate)"), amount: line.amount.money) {
                Text(inAssets ? String(localized: "\(share(line.amount, of: base)) de total activos")
                     : String(localized: "\(share(line.amount, of: base)) de pasivo + patrimonio"))
                    .foregroundStyle(Palette.ink2)
            }
            MacInspectorSection(title: String(localized: "Detalles")) {
                if let account = line.account {
                    MacInspectorRow(String(localized: "Número"), value: account.code)
                }
                MacInspectorRow(String(localized: "Sección"), value: block.title ?? String(localized: "Pasivos y patrimonio"))
                if let account = line.account {
                    MacInspectorRow(String(localized: "Tipo"), value: account.subtype.title)
                    MacInspectorRow(String(localized: "Naturaleza"),
                                    value: line.amount < 0 ? String(localized: "\(natureTitle(account.type.normalBalance)) · contracuenta")
                                        : natureTitle(account.type.normalBalance))
                }
                MacInspectorRow(String(localized: "Saldo"), value: line.amount.money, bold: true)
            }
            MacInspectorSection(title: String(localized: "Composición del balance")) {
                MacBalanceMix(liabilities: report.totalLiabilities, equity: report.totalEquity).padding(.vertical, 6)
            }
        }
    }

    /// `MacBalanza`: la cuenta con su saldo deudor o acreedor, su naturaleza y su peso en el total de su lado.
    @ViewBuilder
    private func trialInspector(_ key: String) -> some View {
        let report = trialBalanceReport
        if let row = report.rows.first(where: { $0.account.id.uuidString == key }) {
            let debit = row.debit > 0
            let amount = debit ? row.debit : row.credit
            let nature = row.account.type.normalBalance
            let contrary = (nature == .debit) != debit
            MacReportFigure(caption: String(localized: "Cuenta \(row.account.code) · \(row.account.subtype.title)"), amount: amount.money) {
                Text(debit ? String(localized: "Saldo deudor al \(asOf.shortDate)") : String(localized: "Saldo acreedor al \(asOf.shortDate)"))
                    .foregroundStyle(Palette.ink2)
            }
            MacInspectorSection(title: String(localized: "Cuenta")) {
                MacInspectorRow(String(localized: "Número"), value: row.account.code)
                MacInspectorRow(String(localized: "Tipo"), value: row.account.subtype.title)
                MacInspectorRow(String(localized: "Naturaleza"), value: natureTitle(nature))
                MacInspectorRow(String(localized: "Estado de destino"),
                                value: row.account.type.isBalanceSheet ? String(localized: "Balance general") : String(localized: "Estado de resultados"))
            }
            MacInspectorSection(title: String(localized: "Saldo")) {
                MacInspectorRow(String(localized: "Débito"), value: debit ? row.debit.money : "—")
                MacInspectorRow(String(localized: "Crédito"), value: debit ? "—" : row.credit.money)
                MacInspectorRow(debit ? String(localized: "% del total deudor") : String(localized: "% del total acreedor"),
                                value: share(amount, of: debit ? report.totalDebit : report.totalCredit))
            }
            Text(contrary ? String(localized: "El saldo es contrario a la naturaleza de la cuenta: puede ser una contracuenta (como la depreciación acumulada) o un registro por revisar.")
                 : String(localized: "El saldo coincide con la naturaleza de la cuenta."))
                .font(.subheadline).foregroundStyle(Palette.ink2)
        }
    }

    /// `MacAntigCobrar` / `MacAntigPagar`: el saldo abierto del cliente o proveedor por tramos y su peso en el total.
    @ViewBuilder
    private func agingInspector(_ key: String, report: AgingReport) -> some View {
        if let row = report.rows.first(where: { "party:\($0.party)" == key }) {
            let late = row.total.saturatingSubtracting(row.amounts[.current] ?? 0)
            MacReportFigure(caption: kind == .receivables ? String(localized: "Cliente · saldo abierto") : String(localized: "Proveedor · saldo abierto"),
                            amount: row.total.money) {
                HStack(spacing: 5) {
                    StatusDot(color: late > 0 ? Palette.red : Palette.green)
                    Text(late > 0 ? String(localized: "\(late.money) vencido") : String(localized: "Al corriente"))
                }
                .foregroundStyle(late > 0 ? Palette.negative : Palette.positive)
            }
            MacInspectorSection(title: String(localized: "Antigüedad")) {
                ForEach(AgingReport.Bucket.allCases, id: \.self) { bucket in
                    let amount = row.amounts[bucket] ?? 0
                    // Como `MacInspectorRow`, con el punto del tramo delante de la etiqueta (canvas `MacAntigCobrar`).
                    HStack(spacing: 6) {
                        StatusDot(color: Self.bucketColors[bucket]!)
                        Text(bucketTitle(bucket)).foregroundStyle(Palette.ink2)
                        Spacer(minLength: 8)
                        Text(amount == 0 ? "—" : amount.money)
                            .foregroundStyle(amount == 0 ? Palette.ink2 : bucket == .current ? Palette.ink : Palette.negative)
                    }
                    .monospacedDigit()
                    .frame(minHeight: 26)
                    .accessibilityElement(children: .combine)
                }
            }
            MacInspectorSection(title: String(localized: "Proporción")) {
                MacInspectorRow(String(localized: "Del total abierto"), value: share(row.total, of: report.total))
            }
        }
    }

    /// Filas de agencia del trimestre elegido (`MacSalesTax`).
    private var salesTaxQuarterRows: [AgencyRow] {
        agencyRows(salesTaxReport, payments: taxPayments(for: Period.quarter.interval(offset: taxQuarter)))
    }

    /// Saldo de Sales Tax Payable según libros (lo que pide «Registrar pago…»).
    private var salesTaxPayable: Int64 {
        accounts.filter { $0.subtype == .salesTaxPayable }.reduce(Int64(0)) { $0.saturatingAdding(ledger.balance(of: $1)) }
    }

    /// `MacSalesTax`: el saldo de la agencia en el trimestre, sus cifras, sus tasas y su declaración.
    @ViewBuilder
    private func salesTaxInspector(_ key: String) -> some View {
        let quarter = Period.quarter.interval(offset: taxQuarter)
        let payments = taxPayments(for: quarter)
        if let row = salesTaxQuarterRows.first(where: { $0.key == key }) {
            let due = Calendar.current.date(byAdding: .day, value: 19, to: quarter.end) ?? quarter.end
            let settled = row.balance <= 0 && row.collected > 0
            let agency = taxRates.compactMap(\.agency).first { $0.id == row.id }
            let lastPayment = payments.filter { $0.agency == row.id }.map(\.date).max()
            Text(row.components.count > 1 ? String(localized: "Tasa combinada · \(percent(row.rateMillionths))")
                 : [row.rates, percent(row.rateMillionths)].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(Palette.ink2)
            MacReportFigure(caption: String(localized: "Saldo por pagar"), amount: row.balance.money) {
                HStack(spacing: 5) {
                    StatusDot(color: settled ? Palette.green : row.balance > 0 ? Palette.orange : Palette.gray)
                    Text(settled ? String(localized: "Trimestre saldado")
                         : row.balance > 0 ? String(localized: "Vence el \(due.shortDate)") : String(localized: "Sin impuesto cobrado"))
                }
                .foregroundStyle(settled ? Palette.positive : row.balance > 0 ? Palette.warning : Palette.ink2)
            }
            MacInspectorSection(title: quarterTitle(taxQuarter)) {
                MacInspectorRow(String(localized: "Ventas gravables"), value: row.taxableSales.money)
                MacInspectorRow(String(localized: "Tasa"), value: percent(row.rateMillionths))
                MacInspectorRow(String(localized: "Impuesto cobrado"), value: row.collected.money)
                MacInspectorRow(String(localized: "Pagado"), value: row.paid.money)
                MacInspectorRow(String(localized: "Saldo"), value: row.balance.money, bold: true)
            }
            if row.components.count > 1 {
                MacInspectorSection(title: String(localized: "Tasas")) {
                    ForEach(row.components) { component in
                        MacInspectorRow(String(localized: "\(component.name) · \(percent(component.rateMillionths))"), value: component.tax.money)
                    }
                }
            }
            MacInspectorSection(title: String(localized: "Declaración")) {
                if let agency {
                    MacInspectorRow(String(localized: "Frecuencia"),
                                    value: (FilingFrequency(rawValue: agency.filingFrequencyRaw) ?? .quarterly).title)
                }
                MacInspectorRow(String(localized: "Estado del pago"),
                                value: lastPayment.map { String(localized: "Pagado el \($0.shortDate)") } ?? String(localized: "Sin pagos registrados"))
                // Canvas «Origen de ventas · Austin, TX»: la regla que eligió la empresa en Impuestos (informativa).
                if let company = companies.first {
                    MacInspectorRow(String(localized: "Origen de ventas"), value: company.salesTaxSourcing.title)
                }
            }
        }
    }
    #endif

    // MARK: Datos de los reportes

    private var balanceSheetReport: BalanceSheet {
        let fiscalStart = (try? Bookkeeper(context: context).fiscalYearStart(containing: asOf))
            ?? Calendar.current.dateInterval(of: .year, for: asOf)?.start
        return ReportBuilder.balanceSheet(accounts: ledger.ledgerAccounts, lines: basisLines, asOf: endOfDay(asOf), fiscalYearStart: fiscalStart)
    }

    private var trialBalanceReport: TrialBalance {
        ReportBuilder.trialBalance(accounts: ledger.ledgerAccounts, lines: basisLines, asOf: endOfDay(asOf))
    }

    // Las listas de facturas y de facturas de proveedor se observan para que los reportes se actualicen solos.
    private var receivablesReport: AgingReport {
        _ = invoices.count
        return (try? Bookkeeper(context: context).receivablesAging(asOf: asOf)) ?? ReportBuilder.aging(items: [], asOf: asOf)
    }

    private var payablesReport: AgingReport {
        _ = bills.count
        return (try? Bookkeeper(context: context).payablesAging(asOf: asOf)) ?? ReportBuilder.aging(items: [], asOf: asOf)
    }

    /// Último instante del día elegido: lo registrado ese día cuenta en el corte.
    private func endOfDay(_ date: Date) -> Date {
        Calendar.current.date(byAdding: DateComponents(day: 1, second: -1), to: Calendar.current.startOfDay(for: date)) ?? date
    }

    private var salesTaxReport: SalesTaxSummary {
        _ = invoices.count
        let interval = isPhone ? interval() : Period.quarter.interval(offset: taxQuarter)
        return (try? Bookkeeper(context: context).salesTaxSummary(from: interval.start, to: interval.end.addingTimeInterval(-1)))
            ?? ReportBuilder.salesTaxSummary(documents: [], from: interval.start, to: interval.end)
    }

    // MARK: Exportar

    /// Cada tipo de reporte exporta su propio contenido.
    private var csvFile: CSVFile {
        switch kind {
        case .income:
            CSVFile(name: String(localized: "Estado de resultados"),
                    text: CSVExport.incomeStatement(incomeStatement(interval()),
                                                    previous: compare ? incomeStatement(interval(offset: -1)) : nil))
        case .balance:
            CSVFile(name: String(localized: "Balance general"), text: CSVExport.balanceSheet(balanceSheetReport))
        case .trial:
            CSVFile(name: String(localized: "Balanza de comprobación"), text: CSVExport.trialBalance(trialBalanceReport))
        case .receivables:
            CSVFile(name: String(localized: "Antigüedad de cuentas por cobrar"),
                    text: CSVExport.aging(receivablesReport, title: String(localized: "Antigüedad de cuentas por cobrar"), partyTitle: String(localized: "Cliente")))
        case .salesTax:
            CSVFile(name: String(localized: "Resumen de sales tax"), text: CSVExport.salesTaxSummary(salesTaxReport))
        case .payables:
            CSVFile(name: String(localized: "Antigüedad de cuentas por pagar"),
                    text: CSVExport.aging(payablesReport, title: String(localized: "Antigüedad de cuentas por pagar"), partyTitle: String(localized: "Proveedor")))
        case .cashFlow:
            CSVFile(name: String(localized: "Flujo de efectivo"), text: CSVExport.cashFlow(cashFlowStatement(interval())))
        case .budget:
            CSVFile(name: kind.fullTitle, text: "")
        }
    }

    /// El reporte como documento para el PDF (los estados; la antigüedad y el sales tax se exportan en CSV).
    private var pdfDocument: ReportDocument? {
        let columns = [columnTitle(offset: 0)] + (compare ? [columnTitle(offset: -1)] : [])
        switch kind {
        case .income:
            return .incomeStatement(incomeStatement(interval()), previous: compare ? incomeStatement(interval(offset: -1)) : nil,
                                    columns: columns, subtitle: periodRange)
        case .balance:
            return .balanceSheet(balanceSheetReport, subtitle: asOfRange)
        case .trial:
            return .trialBalance(trialBalanceReport, subtitle: asOfRange)
        case .cashFlow:
            return .cashFlow(cashFlowStatement(interval()), previous: compare ? cashFlowStatement(interval(offset: -1)) : nil,
                             columns: columns, subtitle: periodRange)
        case .receivables, .payables, .salesTax, .budget:
            return nil
        }
    }
}

// MARK: - Piezas

private extension View {
    /// Medidas de una fila de los reportes del iPhone: cifras tabulares, 16 × 8 de margen, 44 pt de alto y un solo
    /// elemento de accesibilidad.
    func phoneReportRow() -> some View {
        monospacedDigit()
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: Metrics.target, alignment: .leading)
            .accessibilityElement(children: .combine)
    }
}

/// Barras por concepto (`ReportePyG`), con guías: cada concepto en su color (ingresos verde, costos y gastos rojo, como
/// Inicio) y el periodo anterior al lado, en el mismo color más claro (repaso visual, build 56).
private struct ComparisonBars: View {
    struct Bar {
        let title: String
        let current: Int64
        let previous: Int64
        let color: Color
    }

    let bars: [Bar]
    let showsPrevious: Bool

    var body: some View {
        let top = max(1, bars.map { max($0.current, showsPrevious ? $0.previous : 0) }.max() ?? 1)
        GeometryReader { proxy in
            let chartHeight = proxy.size.height - 20
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                    VStack(spacing: 6) {
                        HStack(alignment: .bottom, spacing: 3) {
                            column(bar.current, top: top, height: chartHeight, color: bar.color)
                            if showsPrevious { column(bar.previous, top: top, height: chartHeight, color: Palette.previousPeriod(bar.color)) }
                        }
                        .frame(height: chartHeight, alignment: .bottom)
                        Text(bar.title).font(.caption2).foregroundStyle(Palette.ink2).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .background(alignment: .top) {
                VStack(spacing: 0) {
                    Rectangle().fill(Palette.separator).frame(height: 0.5)
                    Spacer()
                    Rectangle().fill(Palette.separator).frame(height: 0.5)
                }
                .frame(height: chartHeight)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func column(_ amount: Int64, top: Int64, height: CGFloat, color: Color) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
            .fill(color)
            .frame(width: 22, height: max(amount > 0 ? 2 : 0, height * CGFloat(max(0, amount)) / CGFloat(top)))
    }
}

/// Archivo .csv para compartir (no texto suelto), con nombre sugerido.
struct CSVFile: Transferable {
    let name: String
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { Data($0.text.utf8) }
            .suggestedFileName { "\($0.name).csv" }
    }
}

/// Texto de una celda en su color, o en blanco sobre la fila elegida de una tabla del Mac (`MacReportRow`). En iPhone e
/// iPad nunca hay fila elegida: queda en su color.
struct ReportCellText: View {
    let text: String
    var color: Color = Palette.ink2
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        Text(text).foregroundStyle(prominence == .increased ? Palette.onBrandFill : color)
    }
}

#if os(macOS)

// MARK: - Mac: inspector de Inicio, Reportes e Impuestos

/// Inspector de las páginas del Mac que no son tabla (canvas `MacInicio`, `MacPyG`, `MacBalance`, `MacBalanza`,
/// `MacAntigCobrar`, `MacAntigPagar`, `MacSalesTax`, `MacImpuestos`): el mismo inspector nativo de `MacTablePage`
/// (~300 pt a la derecha, botón `sidebar.trailing` de la barra y ⌥⌘I, mostrado u oculto en `macInspectorShown`, igual
/// en todas las páginas) con la fila elegida de la página. Elegir una fila lo abre. Piezas propias de estas páginas;
/// podrían subir a `Shell/MacTablePage.swift`.
extension EnvironmentValues {
    /// `false` solo en las pruebas de humo: `ImageRenderer` no puede alojar el `.inspector` nativo (se cae con «no
    /// current update to enqueue action to»). En la app siempre es `true`.
    @Entry var macReportInspectorEnabled = true
}

private struct MacReportInspector<Inspector: View, Actions: View>: ViewModifier {
    let title: String
    let hasSelection: Bool
    let placeholder: String
    /// Lo elegido a mano: al cambiar, el inspector se abre.
    let selectionKey: String?
    let qaSelectRow: ((Int) -> Void)?
    /// `false`: la página no tiene nada que inspeccionar (Inicio la primera vez): sin inspector (ni botón, con
    /// `macInspectorToggle(isAvailable:)`).
    let isAvailable: Bool
    let inspector: () -> Inspector
    let actions: () -> Actions
    @AppStorage("macInspectorShown") private var shown = true
    @Environment(\.macReportInspectorEnabled) private var enabled
    #if DEBUG
    @State private var qaApplied = false
    #endif

    func body(content: Content) -> some View {
        withInspector(content)
            .onChange(of: selectionKey) { _, key in if key != nil { shown = true } }
            #if DEBUG
            .onAppear {
                // Una vez por página: la primera que aparece puede ser una copia que SwiftUI descarta enseguida.
                guard !qaApplied else { return }
                qaApplied = true
                MacReportQA.apply(shown: $shown, selectRow: qaSelectRow)
            }
            #endif
    }

    /// Sin el interruptor (pruebas de humo) no se monta el `.inspector`: aunque esté cerrado, `ImageRenderer` se cae.
    @ViewBuilder
    private func withInspector(_ content: Content) -> some View {
        if enabled {
            content.assistantBubbleArea().inspector(isPresented: isAvailable ? $shown : .constant(false)) {
                column.inspectorColumnWidth(min: 260, ideal: 300, max: 420)
            }
        } else {
            content
        }
    }

    /// Como el de `MacTablePage`: título de 15 bold, el contenido con scroll y los botones al pie.
    private var column: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.title3.weight(.bold))
                .lineLimit(1)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            if hasSelection {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) { inspector() }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                }
                VStack(spacing: 8) { actions() }
                    .padding(16)
            } else {
                ContentUnavailableView {
                    Label("Sin selección", systemImage: "sidebar.trailing")
                } description: {
                    Text(placeholder)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Sin fondo propio: el gris del sistema, el de la barra lateral (como Tamio).
    }
}

/// Botón `sidebar.trailing` de la barra que muestra u oculta el inspector (⌥⌘I). Va aparte del inspector para ponerlo
/// antes que la barra de la página: así queda el último por la derecha, como en el canvas.
private struct MacInspectorToggle: ViewModifier {
    let isAvailable: Bool
    @AppStorage("macInspectorShown") private var shown = true

    func body(content: Content) -> some View {
        content.toolbar {
            if isAvailable {
                ToolbarItem(placement: .primaryAction) {
                    Button { shown.toggle() } label: {
                        Label(shown ? "Ocultar inspector" : "Mostrar inspector", systemImage: "sidebar.trailing")
                    }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                    .help(shown ? "Ocultar inspector (⌥⌘I)" : "Mostrar inspector (⌥⌘I)")
                    .tint(shown ? Palette.brand : Palette.ink)
                }
            }
        }
    }
}

extension View {
    /// Botón del inspector en la barra; aplicarlo antes del `.toolbar` de la página (ver `MacInspectorToggle`).
    func macInspectorToggle(isAvailable: Bool = true) -> some View {
        modifier(MacInspectorToggle(isAvailable: isAvailable))
    }

    /// Inspector del Mac con lo elegido en la página (ver `MacReportInspector`). `qaSelectRow` elige la fila N con
    /// `-qa.fila N` (solo Debug).
    func macReportInspector<Inspector: View, Actions: View>(
        title: String, hasSelection: Bool, placeholder: String, selectionKey: String?,
        qaSelectRow: ((Int) -> Void)? = nil, isAvailable: Bool = true,
        @ViewBuilder inspector: @escaping () -> Inspector,
        @ViewBuilder actions: @escaping () -> Actions
    ) -> some View {
        modifier(MacReportInspector(title: title, hasSelection: hasSelection, placeholder: placeholder, selectionKey: selectionKey,
                                    qaSelectRow: qaSelectRow, isAvailable: isAvailable, inspector: inspector, actions: actions))
    }
}

#if DEBUG
/// `-qa.inspector 0|1` y `-qa.fila N` también en Inicio, Reportes e Impuestos (como `QALaunch` en las tablas).
private enum MacReportQA {
    static func apply(shown: Binding<Bool>, selectRow: ((Int) -> Void)?) {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "qa.inspector") != nil { shown.wrappedValue = defaults.bool(forKey: "qa.inspector") }
        if defaults.object(forKey: "qa.fila") != nil {
            let index = defaults.integer(forKey: "qa.fila")
            // Un momento después: al aparecer, las consultas de la página aún pueden venir vacías.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                selectRow?(index)
            }
        }
    }
}
#endif

/// Cifra de cabecera del inspector (canvas `MacPyG`, `MacBalance`, `MacInicio`…): leyenda gris, importe de 24 y una nota.
struct MacReportFigure<Foot: View>: View {
    let caption: String
    let amount: String
    @ViewBuilder var foot: Foot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(caption).font(.subheadline).foregroundStyle(Palette.ink2)
            Text(amount).font(.amount(24)).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.6)
            foot.font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Fila elegible de las tablas propias del Mac (Inicio, Reportes, Impuestos): como `TableRow`, con su cebra, y la
/// elegida rellena de Tinta con el texto en blanco (`ReportCellText`, `MacCellText` y `MacCellStatus` cambian solos).
/// Un clic la elige y abre el inspector.
struct MacReportRow<Content: View>: View {
    let isSelected: Bool
    var zebra = false
    let select: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: TableCard<EmptyView, EmptyView>.columnSpacing) { content }
                .font(.body)
                .monospacedDigit()
                .foregroundStyle(isSelected ? Palette.onBrandFill : Palette.ink)
                .padding(.horizontal, TableCard<EmptyView, EmptyView>.inset)
                .frame(minHeight: Metrics.target)
        }
        .background(isSelected ? Palette.brandFill : zebra ? Palette.surface : Color.clear)
        .environment(\.backgroundProminence, isSelected ? .increased : .standard)
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select() }
    }
}

/// Dos barras horizontales del inspector de `MacPyG` y del flujo: el periodo frente al anterior, en el mismo color (el
/// anterior más claro; repaso visual, build 56).
private struct MacCompareBars: View {
    let current: (title: String, amount: Int64)
    let previous: (title: String, amount: Int64)
    /// Ingresos verde, costos y gastos rojo (como Inicio); totales mixtos y flujo, Tinta.
    var color: Color = Palette.brand

    var body: some View {
        let top = max(1, abs(current.amount), abs(previous.amount))
        VStack(alignment: .leading, spacing: 6) {
            bar(current.title, current.amount, top: top, color: color)
            bar(previous.title, previous.amount, top: top, color: Palette.previousPeriod(color))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(current.title): \(current.amount.money), \(previous.title): \(previous.amount.money)")
    }

    private func bar(_ title: String, _ amount: Int64, top: Int64, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.subheadline).foregroundStyle(Palette.ink2).frame(width: 64, alignment: .leading)
            Capsule().fill(Palette.surface2).frame(height: 8)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule().fill(color).frame(width: max(amount == 0 ? 0 : 3, proxy.size.width * CGFloat(abs(amount)) / CGFloat(top)))
                    }
                }
        }
    }
}

/// Barra apilada Pasivos (naranja) · Patrimonio (Tinta) con su leyenda (`MacBalance`, «Composición del balance»).
private struct MacBalanceMix: View {
    let liabilities: Int64
    let equity: Int64

    var body: some View {
        let total = max(0, liabilities) + max(0, equity)
        let share = total == 0 ? 0 : Double(max(0, liabilities)) / Double(total)
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { proxy in
                HStack(spacing: share > 0 && share < 1 ? 2 : 0) {
                    if share > 0 { Rectangle().fill(Palette.orange).frame(width: (proxy.size.width - 2) * share) }
                    if share < 1 && total > 0 { Rectangle().fill(Palette.brand) }
                }
            }
            .frame(height: 8)
            .background(Palette.surface2)
            .clipShape(Capsule())
            HStack(spacing: 12) {
                HStack(spacing: 5) { StatusDot(color: Palette.orange); Text("Pasivos \(percent(share))") }
                HStack(spacing: 5) { StatusDot(color: Palette.brand); Text("Patrimonio \(percent(total == 0 ? 0 : 1 - share))") }
            }
            .font(.subheadline).foregroundStyle(Palette.ink2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Composición del balance")
        .accessibilityValue("Pasivos \(percent(share)), patrimonio \(percent(total == 0 ? 0 : 1 - share))")
    }

    private func percent(_ value: Double) -> String {
        (value * 100).formatted(.number.precision(.fractionLength(1))) + "%"
    }
}

#endif

#Preview {
    NavigationStack { ReportsView() }.modelContainer(SampleData.makeContainer())
}

/// Reportes con los libros vacíos (empresa nueva): qué son y que se arman solos, con el botón para empezar. Los
/// reportes siguen debajo, en cero.
private struct ReportsIntro: View {
    let onCreate: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "chart.bar.xaxis").font(.title2).foregroundStyle(Palette.brand).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("Tus reportes se arman solos").font(.headline).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                Text("Aquí ves si el negocio gana dinero, cuánto tiene y quién te debe. Salen de tus facturas y tus gastos: no tienes que escribir nada.")
                    .font(.subheadline).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
                Button("Crear mi primera factura") { SubscriptionStore.shared.whenWritable(onCreate) }
                    .buttonStyle(.primaryCompact)
                    .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 16)
    }
}
