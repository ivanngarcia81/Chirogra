import ChirograCore
import ChirograData
import SwiftData
import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

// MARK: - Bancos conectados (canvas «Chirogra — 1.5», `Bancos`, `BancoDetalle`)

/// Los bancos conectados de la empresa: cada uno con su estado y adónde va cada cuenta; tocar uno abre su detalle
/// (cambiar adónde va cada cuenta y desde cuándo, actualizar, desconectar). «Volver a entrar» en el que lo pide.
struct ConnectedBanksView: View {
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery(sort: \BankConnection.connectedAt) private var connections: [BankConnection]
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @State private var sync = BankFeedSync.shared
    @State private var subscription = SubscriptionStore.shared
    @State private var connecting = false
    @State private var reconnecting: BankConnection?
    @State private var showsPlans = false
    @State private var detail: BankConnection?

    private var shown: [BankConnection] { connections.filter { $0.status != .disconnected } }
    /// Tope de bancos del plan (10; 25 con el de contadores).
    private var limit: Int { subscription.plan == .accountant ? 25 : 10 }
    /// «2 de 10 bancos» solo con un plan que trae el banco, como en Cuenta de Chirogra (sin él, «0 de 10» confundía;
    /// revisión 3).
    private var subtitle: String? {
        BankPlanCount.shows(subscription) ? String(localized: "\(shown.count) de \(limit) bancos") : nil
    }
    private var atLimit: Bool { shown.count >= limit }
    /// Este aparato no tiene sesión (canvas `BancosSinSesion`): se ven, no se tocan.
    private var noSession: Bool { shown.contains { sync.access(to: $0) == .noSession } }
    private var canAdd: Bool { !atLimit && !noSession }

    var body: some View {
        List {
            if noSession {
                Section {
                    BankAccessCard(kind: .noSessionBanks).listRowInsets(EdgeInsets())
                }
            }
            if atLimit {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            StatusDot(color: Palette.orange)
                            Text("Llegaste al tope de tu plan").foregroundStyle(Palette.warning)
                        }
                        .font(.footnote)
                        Text(limit >= 25
                             ? String(localized: "Chirogra para contadores llega a 25 bancos. Desconecta uno que ya no uses para conectar otro.")
                             : String(localized: "Chirogra + Bank llega a 10 bancos. Desconecta uno que ya no uses, o pasa a Chirogra para contadores, que llega a 25."))
                            .font(.subheadline).foregroundStyle(Palette.ink2)
                        if limit < 25 {
                            Button("Ver planes") { showsPlans = true }
                                .buttonStyle(.plain).foregroundStyle(Palette.brand).frame(minHeight: Metrics.target)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            if shown.isEmpty {
                Section {
                    VStack(spacing: 6) {
                        Image(systemName: "link").font(.system(size: 40, weight: .light)).foregroundStyle(Palette.ink2)
                            .padding(.bottom, 6).accessibilityHidden(true)
                        Text("Ningún banco conectado").font(.title3.bold()).foregroundStyle(Palette.ink)
                        Text("Los movimientos que ya trajiste siguen en tus libros. Conecta un banco para que vuelvan a llegar solos.")
                            .font(.subheadline).foregroundStyle(Palette.ink2).frame(maxWidth: 290)
                        Button { connecting = true } label: { Label("Conectar banco", systemImage: "link") }
                            .buttonStyle(.primary).padding(.top, 14)
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
            }
            ForEach(shown) { connection in
                bankSection(connection)
            }
            if !shown.isEmpty {
                if canAdd {
                    Section {
                        Button { connecting = true } label: { Label("Conectar otro banco", systemImage: "link") }
                            .buttonStyle(.primary)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets())
                    }
                }
                Section {} footer: {
                    Text(verbatim: footer)
                }
            }
        }
        .groupedList()
        .padReadingList(PadReading.detail)
        .screenBackground()
        .navigationTitle("Bancos conectados")
        .modifier(OptionalNavigationSubtitle(text: subtitle))
        .headerTitle()
        .toolbar {
            if canAdd, !shown.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("Conectar otro banco", systemImage: "link") { connecting = true }.headerButton()
                }
            }
        }
        .refreshable { await sync.syncAll(context: modelContext) }
        .task { await sync.syncAll(context: modelContext, automatic: true) }
        .sheet(isPresented: $connecting) { BankConnectFlow(reconnect: nil) }
        .sheet(item: $reconnecting) { BankConnectFlow(reconnect: $0) }
        .sheet(isPresented: $showsPlans) {
            BankPlansSheet(origin: .settings) { showsPlans = false }
        }
        .navigationDestination(item: $detail) { BankDetailView.page($0) }
        #if DEBUG
        .task { await QABankFeeds.run(context: modelContext) }
        // `-qa.bancoDetalle 1`: abre el detalle del primer banco.
        .task {
            guard UserDefaults.standard.bool(forKey: "qa.bancoDetalle") else { return }
            try? await Task.sleep(for: .seconds(1))
            detail = shown.first
        }
        #endif
    }

    /// El pie de la lista: sin sesión o con un banco de otra cuenta, qué se puede hacer desde aquí.
    private var footer: String {
        if noSession {
            return String(localized: "Toca un banco para ver adónde va cada cuenta. Los cambios se hacen con sesión iniciada.")
        }
        let others = shown.filter { sync.access(to: $0) == .otherAccount }.map(\.institutionName)
        if !others.isEmpty {
            let names = ListFormatter.localizedString(byJoining: others)
            return others.count == 1
                ? String(localized: "\(names) lo conectó otra persona con su Apple ID: lo ves aquí, pero solo esa cuenta puede cambiarlo o desconectarlo.")
                : String(localized: "\(names) los conectó otra persona con su Apple ID: los ves aquí, pero solo esa cuenta puede cambiarlos o desconectarlos.")
        }
        return String(localized: "Solo lectura: Chirogra ve movimientos y saldos, no mueve dinero. Toca un banco para cambiar adónde va cada cuenta, desde cuándo traer o desconectarlo.")
    }

    /// Un banco (canvas `Bancos`): logo, nombre y estado, que abre su detalle; debajo, cada cuenta del banco y adónde va.
    @ViewBuilder
    private func bankSection(_ connection: BankConnection) -> some View {
        let state = sync.liveState(of: connection)
        let access = sync.access(to: connection)
        Section {
            NavigationLink { BankDetailView.page(connection) } label: {
                HStack(spacing: 12) {
                    BankLogo(connection: connection, size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: connection.institutionName.isEmpty ? String(localized: "Banco") : connection.institutionName)
                            .font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                        BankStateLine(state: state, detail: access == .otherAccount ? " · " + String(localized: "de otra cuenta de Chirogra") : nil)
                    }
                }
                .frame(minHeight: 52)
            }
            ForEach(feeds.filter { $0.connectionID == connection.id }) { feed in
                feedRow(feed)
            }
            if state == .needsLogin, access != .otherAccount {
                Button("Volver a entrar") { reconnecting = connection }
                    .buttonStyle(.primary)
                    .padding(.vertical, 4)
            }
        }
    }

    /// «Business Checking ••4821 / → Corriente ••4821 · desde el 15 nov 2026»; «No se trae» en gris.
    private func feedRow(_ feed: BankFeed) -> some View {
        let account = feed.accountID.flatMap { id in accounts.first { $0.id == id } }
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: feed.displayName).font(.subheadline).foregroundStyle(Palette.ink2)
                Text(verbatim: account.map { "→ \($0.maskedName)" } ?? String(localized: "No se trae")).foregroundStyle(Palette.ink)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if account != nil {
                Text("desde el \(feed.importFrom.formatted(.appDateTime.day().month(.abbreviated).year()))")
                    .font(.footnote).foregroundStyle(Palette.ink2).multilineTextAlignment(.trailing)
            }
        }
        .frame(minHeight: 50)
        .opacity(account == nil ? 0.55 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// Un banco conectado (canvas `BancoDetalle`): estado y «Actualizar ahora», adónde va cada cuenta y desde cuándo (se
/// guarda al momento), los datos de la conexión y «Desconectar» con su confirmación.
struct BankDetailView: View {
    let connection: BankConnection
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var sync = BankFeedSync.shared
    @State private var model: BankFeedChoices
    @State private var reconnecting = false
    @State private var choosingAccounts = false
    @State private var asksDisconnect = false
    @State private var errorMessage: String?
    /// `-qa.bancoSaltados 1` (Debug): abre «Saltados por repetidos» al entrar.
    @State private var showsSkipped = false
    @CompanyQuery(filter: BankTransaction.visible(#Predicate { $0.sourceRaw == "plaid" })) private var plaid: [BankTransaction]
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \BankConnection.connectedAt) private var connections: [BankConnection]
    /// Los movimientos sin cuenta: lo saltado por repetido al volver a conectar (`BankTransaction.isOverlapMark`).
    @CompanyQuery(filter: #Predicate<BankTransaction> { $0.accountID == nil }) private var overlapMarks: [BankTransaction]

    init(connection: BankConnection) {
        self.connection = connection
        _model = State(initialValue: BankFeedChoices(connection: connection, autosave: true))
    }

    private var access: BankFeedSync.Access { sync.access(to: connection) }
    private var mine: Bool { access == .full }

    /// « · actualizado hace 5 min», y sin sesión « · actualizado hace 20 min, en otro aparato».
    private func stateDetail(_ state: BankLiveState) -> String {
        guard case .upToDate(let date?) = state else { return state.when }
        let when = BankLiveState.relative(date)
        return " · " + (access == .noSession ? String(localized: "actualizado \(when), en otro aparato")
                        : String(localized: "actualizado \(when)"))
    }

    /// Movimientos que llegaron de este banco (tras reconectar, sin los del banco de antes en la misma cuenta).
    private var broughtCount: Int {
        BankFeedRules.broughtCount(of: connection, feeds: feeds, connections: connections, transactions: plaid)
    }

    /// Lo que este banco se saltó por repetido al volver a conectarlo (revisión externa del 10-dic, 3).
    private var skippedCount: Int {
        BankFeedRules.overlapSkipped(of: connection, feeds: feeds, connections: connections, marks: overlapMarks).count
    }

    var body: some View {
        let state = sync.liveState(of: connection)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    BankLogo(connection: connection, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: connection.institutionName).font(.title.bold()).foregroundStyle(Palette.ink)
                            .lineLimit(2).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            StatusDot(color: state.dot)
                            // Un solo texto, para que lo largo («…, en otro aparato») siga en la línea de abajo.
                            Text("\(Text(verbatim: state.word).foregroundStyle(state.textColor))\(Text(verbatim: stateDetail(state)).foregroundStyle(Palette.ink2))")
                        }
                        .font(.subheadline)
                        .accessibilityElement(children: .combine)
                    }
                    Spacer(minLength: 0)
                    if mine, state != .needsLogin {
                        Button {
                            Task { await sync.sync(connection, books: Bookkeeper(context: modelContext)) }
                        } label: {
                            Image(systemName: "arrow.clockwise").font(.body.weight(.medium)).foregroundStyle(Palette.ink)
                                .frame(width: Metrics.target, height: Metrics.target)
                                .glassEffect(.regular.interactive(), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(sync.syncing.contains(connection.serverID))
                        .accessibilityLabel("Actualizar ahora")
                    }
                }
                .padding(.horizontal, Metrics.gutter)

                switch access {
                case .full:
                    if state == .needsLogin {
                        Button("Volver a entrar") { reconnecting = true }
                            .buttonStyle(.primary)
                            .padding(.horizontal, Metrics.gutter).padding(.top, 14)
                    }
                case .noSession:
                    BankAccessCard(kind: .noSessionBank).bankCard()
                        .padding(.horizontal, Metrics.gutter).padding(.top, 18)
                case .otherAccount:
                    BankAccessCard(kind: .otherAccount).bankCard()
                        .padding(.horizontal, Metrics.gutter).padding(.top, 18)
                }

                SectionLabel(text: String(localized: "Cuentas de este banco"))
                    .padding(.horizontal, 32).padding(.top, 22).padding(.bottom, 7)
                VStack(spacing: 12) {
                    if sync.hasNewAccounts(connection) { newAccountCard }
                    BankFeedCards(model: model, balanceOnRight: true, readOnly: !mine)
                }
                .padding(.horizontal, Metrics.gutter)
                if mine, !sync.hasNewAccounts(connection) {
                    // «Elegir otras cuentas» (canvas `BancoOtras`): compartir más cuentas de este banco.
                    Button { choosingAccounts = true } label: {
                        Text("Elegir otras cuentas").foregroundStyle(Palette.brand)
                            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                            .padding(.horizontal, 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .bankCard()
                    .padding(.horizontal, Metrics.gutter).padding(.top, 12)
                    Text("Abre la ventana de Plaid para compartir más cuentas de este banco. Las que ya traes no cambian.")
                        .font(.footnote).foregroundStyle(Palette.ink2)
                        .padding(.horizontal, 32).padding(.top, 7)
                }

                SectionLabel(text: String(localized: "Conexión"))
                    .padding(.horizontal, 32).padding(.top, 22).padding(.bottom, 7)
                VStack(spacing: 0) {
                    infoRow(String(localized: "Conectado"), connectedText, first: true)
                    infoRow(String(localized: "Movimientos traídos"), "\(broughtCount)")
                    if skippedCount > 0 { skippedRow }
                    infoRow(String(localized: "Acceso"), String(localized: "Solo lectura · con Plaid"))
                }
                .bankCard()
                .padding(.horizontal, Metrics.gutter)

                if mine {
                    Button(role: .destructive) { asksDisconnect = true } label: {
                        Text("Desconectar").frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.negative)
                    .bankCard()
                    .padding(.horizontal, Metrics.gutter).padding(.top, 20)
                    Text("Chirogra deja de leer este banco. Lo ya traído se queda en tus libros.")
                        .font(.footnote).foregroundStyle(Palette.ink2)
                        .padding(.horizontal, 32).padding(.top, 7)
                }
            }
            .padding(.vertical, 12)
            .padReadingColumn()
        }
        .background(Palette.background)
        .navigationTitle(connection.institutionName)
        .inlineTitle()
        .refreshable { if mine { await sync.sync(connection, books: Bookkeeper(context: modelContext)) } }
        .onAppear { model.load(books: Bookkeeper(context: modelContext), isNew: false) }
        .failureAlert($model.errorMessage)
        .failureAlert($errorMessage)
        .sheet(isPresented: $reconnecting) { BankConnectFlow(reconnect: connection) }
        .sheet(isPresented: $choosingAccounts) { BankConnectFlow(newAccountsFor: connection) }
        #if DEBUG
        .stableDestination(isPresented: $showsSkipped) { OverlapSkippedList(connection: connection) }
        .task {
            guard QABanking.skippedStep > 0 else { return }
            try? await Task.sleep(for: .seconds(1))
            showsSkipped = skippedCount > 0
        }
        #endif
        // Traer una cuenta que no se traía o «Traer desde» más atrás: lo de antes ya pasó sin entrar; se vuelve a traer.
        .onChange(of: model.refetchRequests) {
            Task { await sync.restart(connection, books: Bookkeeper(context: modelContext)) }
        }
        .alert(Text("¿Desconectar \(connection.institutionName)?"), isPresented: $asksDisconnect) {
            Button("Desconectar", role: .destructive) { Task { await disconnect() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Chirogra deja de leer este banco. Los \(broughtCount) movimientos ya traídos se quedan en tus libros.")
        }
    }

    /// «Cuenta nueva» (canvas `BancoCuentaNueva`): el banco avisó de una cuenta que aún no se compartió.
    private var newAccountCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                IconTile(systemImage: "creditcard", foreground: Palette.surface2, symbol: Palette.ink)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        StatusDot(color: Palette.blue)
                        Text("Cuenta nueva").foregroundStyle(Palette.info)
                    }
                    .font(.footnote)
                    Text("\(connection.institutionName) tiene una cuenta nueva").font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                    Text("\(connection.institutionName) avisó de esta cuenta. Todavía no entra en tus libros.")
                        .font(.subheadline).foregroundStyle(Palette.ink2)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
            }
            Button("Elegir otras cuentas") { choosingAccounts = true }.buttonStyle(.primary)
        }
        .padding(16)
        .bankCard()
    }

    /// «5 dic 2026»; el de otra cuenta, «12 nov 2026 · por otra cuenta».
    private var connectedText: String {
        let date = connection.connectedAt.formatted(.appDateTime.day().month(.abbreviated).year())
        return access == .otherAccount ? String(localized: "\(date) · por otra cuenta") : date
    }

    /// «Saltados por repetidos  2 ›»: abre la lista, desde donde se traen a «Por revisar».
    private var skippedRow: some View {
        NavigationLink { OverlapSkippedList.page(connection) } label: {
            HStack {
                Text("Saltados por repetidos").foregroundStyle(Palette.ink)
                Spacer(minLength: 8)
                Text(verbatim: "\(skippedCount)").foregroundStyle(Palette.ink2)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.ink2)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: Metrics.target)
            .padding(.trailing, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Rectangle().fill(Palette.separator).frame(height: 0.5) }
        .padding(.leading, 16)
    }

    private func infoRow(_ title: String, _ value: String, first: Bool = false) -> some View {
        HStack {
            Text(verbatim: title).foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            Text(verbatim: value).foregroundStyle(Palette.ink2)
        }
        .frame(minHeight: Metrics.target)
        .padding(.trailing, 16)
        .overlay(alignment: .top) { if !first { Rectangle().fill(Palette.separator).frame(height: 0.5) } }
        .padding(.leading, 16)
        .accessibilityElement(children: .combine)
    }

    private func disconnect() async {
        do {
            try await sync.disconnect(connection, books: Bookkeeper(context: modelContext))
            dismiss()
        } catch {
            errorMessage = BankText.message(for: error)
        }
    }
}

extension BankDetailView {
    /// El detalle de un banco para abrirlo con `NavigationLink` o `navigationDestination`: creado una sola vez mientras
    /// sea el mismo banco (`StablePage`). Creado a pelo, cada vez que la pantalla de detrás se rehacía se creaba de nuevo,
    /// sus `@CompanyQuery` volvían a leer, la pila se actualizaba y lo volvía a crear: la app se quedaba colgada al 100 %
    /// de CPU al tocar el banco en «Bancos conectados» (8-dic, build 81, en el iPhone de Iván).
    static func page(_ connection: BankConnection) -> some View {
        StablePage(key: connection.id) { BankDetailView(connection: connection) }.equatable()
    }
}

/// `navigationSubtitle` solo si hay texto (uno vacío dejaba el hueco).
private struct OptionalNavigationSubtitle: ViewModifier {
    let text: String?

    func body(content: Content) -> some View {
        if let text { content.navigationSubtitle(text) } else { content }
    }
}

/// El logo del banco (de Plaid) o un círculo con su inicial.
struct BankLogo: View {
    let connection: BankConnection
    /// Lado en puntos con el tamaño de letra normal (crece con la letra dinámica): 30 en las filas, 36 en los avisos, 48
    /// y 64 en las hojas.
    var size: CGFloat = 36
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        let side = size * scale
        Group {
            if let data = connection.logo, let image = Self.image(data) {
                image.resizable().scaledToFit()
            } else {
                Text(verbatim: String(connection.institutionName.prefix(1)).uppercased())
                    .font(.system(size: side * 0.44, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(hex: connection.colorHex) ?? Palette.brandFill)
            }
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    static func image(_ data: Data) -> Image? {
        #if canImport(UIKit)
        UIImage(data: data).map(Image.init(uiImage:))
        #else
        NSImage(data: data).map(Image.init(nsImage:))
        #endif
    }
}

extension Color {
    /// «#0A4A8F» o «0A4A8F».
    init?(hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

/// Textos de los errores del banco.
enum BankText {
    static func message(for error: Error) -> String {
        switch error as? BankServerError {
        case .notSignedIn: String(localized: "Inicia sesión con Apple para usar el banco.")
        case .offline: String(localized: "Sin conexión a internet.")
        case .noPlan: String(localized: "Hace falta el plan Chirogra + Bank.")
        case .limit: String(localized: "Ya tienes conectados todos los bancos que admite tu plan.")
        case .busy: String(localized: "Otro aparato está trayendo los movimientos; llegarán por iCloud.")
        case .needsLogin: String(localized: "El banco pide que vuelvas a entrar.")
        case .notFound: String(localized: "Este banco ya no está conectado.")
        case .disabled: String(localized: "La conexión con bancos de Chirogra no está disponible ahora. Inténtalo más tarde.")
        case .plaid: String(localized: "El banco no respondió. Inténtalo más tarde.")
        case .reviewCode: String(localized: "Ese código de prueba no vale. Revísalo o sigue sin él.")
        case .reviewHasBanks: String(localized: "El código de prueba es para una cuenta sin bancos conectados.")
        case .statementsLimit: String(localized: "Ya pediste varios extractos a este banco en el último mes. Podrás pedir otro en unos días.")
        case .monthlyLimit: String(localized: "Pediste muchos extractos en el último mes. Podrás pedir otro en unos días.")
        case .trialLimit: String(localized: "Durante la prueba gratis puedes conectar 2 bancos y pedir 2 extractos. Cuando empiece tu suscripción tendrás el tope de tu plan.")
        case .connectionsLimit: String(localized: "Conectaste muchos bancos en el último mes. Podrás conectar otro en unos días.")
        case .turnExpired, .server, nil: String(localized: "No se pudo hablar con el servidor de Chirogra.")
        }
    }
}

#if DEBUG
/// Pruebas en el simulador sin tocar: `-qa.bancoPrueba <secreto> -qa.bancoConectar 1` conecta el banco de prueba de
/// Plaid (sandbox), ata cada cuenta a la sugerida (o a una nueva), desde hace 90 días, y sincroniza.
enum QABankFeeds {
    static func run(context: ModelContext) async {
        guard UserDefaults.standard.bool(forKey: "qa.bancoConectar"), BankServer.testSecret != nil else { return }
        UserDefaults.standard.set(false, forKey: "qa.bancoConectar")
        let books = Bookkeeper(context: context)
        do {
            let result = try await BankServer.connectTest(company: try books.resolvedCompanyID())
            let connection = try books.addBankConnection(result, environment: .sandbox, ownerID: BankFeedSync.shared.currentOwner)
            let start = Calendar.current.date(byAdding: .day, value: -90, to: Calendar.current.startOfDay(for: Date()))!
            for feed in try books.bankFeeds(of: connection) {
                let account = try books.suggestedLedgerAccount(for: feed) ?? books.createLedgerAccount(for: feed)
                try books.setBankFeed(feed, account: account, importFrom: start)
            }
            // Plaid tarda en tener el historial del banco recién conectado: se insiste un poco.
            for _ in 0..<6 {
                let summary = await BankFeedSync.shared.sync(connection, books: books)
                print("QA banco: \(String(describing: summary)) historial \(connection.history)")
                if connection.history != .fetching, (summary?.added ?? 0) > 0 { break }
                try? await Task.sleep(for: .seconds(10))
            }
        } catch {
            print("QA banco: fallo \(error)")
        }
    }
}
#endif
