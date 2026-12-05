import AuthenticationServices
import ChirograCore
import ChirograData
import SwiftData
import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

// MARK: - Bancos conectados (1.5, docs/PLAN-1.5.md)
//
// Primera versión, con el estilo de Banca, para probar el camino completo. La forma final sale del canvas de la 1.5
// (encargo en docs/DISEÑO-1.5.md).

/// Los bancos conectados de la empresa: su estado, sus cuentas y adónde va cada una; conectar, actualizar, volver a
/// entrar y desconectar.
struct ConnectedBanksView: View {
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery(sort: \BankConnection.connectedAt) private var connections: [BankConnection]
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @State private var sync = BankFeedSync.shared
    @State private var connecting = false
    @State private var reconnecting: BankConnection?
    @State private var mapping: BankConnection?
    @State private var disconnecting: BankConnection?
    @State private var errorMessage: String?

    private var shown: [BankConnection] { connections.filter { $0.status != .disconnected } }

    var body: some View {
        List {
            if shown.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Conecta tu banco y los movimientos llegan solos a «Por revisar».")
                            .font(.headline)
                        Text("Solo lectura: Chirogra no mueve dinero. La contraseña la escribes en la ventana de Plaid.")
                            .foregroundStyle(Palette.ink2)
                    }
                    .padding(.vertical, 6)
                }
            }
            ForEach(shown) { connection in
                connectionSection(connection)
            }
            Section {
                Button { connecting = true } label: {
                    Label("Conectar banco", systemImage: "plus.circle")
                }
            }
        }
        .groupedList()
        .screenBackground()
        .navigationTitle("Bancos conectados")
        .refreshable { await sync.syncAll(context: modelContext) }
        .task { await sync.syncAll(context: modelContext, automatic: true) }
        .sheet(isPresented: $connecting) {
            BankConnectSheet(reconnect: nil) { connection in mapping = connection }.editorSheetSizing()
        }
        .sheet(item: $reconnecting) { connection in
            BankConnectSheet(reconnect: connection) { _ in }.editorSheetSizing()
        }
        .sheet(item: $mapping) { connection in
            NavigationStack { BankFeedMappingView(connection: connection) }.editorSheetSizing()
        }
        .confirmationDialog("¿Desconectar este banco?", isPresented: Binding(get: { disconnecting != nil },
                                                                            set: { if !$0 { disconnecting = nil } }),
                            presenting: disconnecting) { connection in
            Button("Desconectar", role: .destructive) {
                Task {
                    do { try await sync.disconnect(connection, books: Bookkeeper(context: modelContext)) }
                    catch { errorMessage = BankText.message(for: error) }
                }
            }
        } message: { connection in
            Text("Chirogra deja de leer \(connection.institutionName). Los movimientos ya traídos se quedan en tus libros.")
        }
        .failureAlert($errorMessage)
        #if DEBUG
        .task { await QABankFeeds.run(context: modelContext, mapping: $mapping) }
        #endif
    }

    @ViewBuilder
    private func connectionSection(_ connection: BankConnection) -> some View {
        let mine = sync.isMine(connection)
        Section {
            HStack(spacing: 12) {
                BankLogo(connection: connection)
                VStack(alignment: .leading, spacing: 2) {
                    Text(connection.institutionName.isEmpty ? String(localized: "Banco") : connection.institutionName)
                        .font(.headline)
                    BankStatusLine(connection: connection, mine: mine, syncing: sync.syncing.contains(connection.serverID),
                                   problem: sync.problems[connection.serverID])
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            ForEach(feeds.filter { $0.connectionID == connection.id }) { feed in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: feed.displayName)
                        Text(verbatim: destination(of: feed)).font(.footnote).foregroundStyle(Palette.ink2)
                    }
                    Spacer(minLength: 8)
                    if let balance = feed.currentBalance {
                        Text(Money(minorUnits: balance).formatted()).monospacedDigit().foregroundStyle(Palette.ink2)
                    }
                }
            }
            if mine {
                if connection.status == .needsLogin {
                    Button("Volver a entrar al banco") { reconnecting = connection }
                } else {
                    Button("Actualizar ahora") {
                        Task { await sync.sync(connection, books: Bookkeeper(context: modelContext)) }
                    }
                    .disabled(sync.syncing.contains(connection.serverID))
                }
                Button("Elegir cuentas") { mapping = connection }
                Button("Desconectar", role: .destructive) { disconnecting = connection }
            }
        }
    }

    private func destination(of feed: BankFeed) -> String {
        guard let id = feed.accountID, let account = accounts.first(where: { $0.id == id }) else {
            return String(localized: "No se trae")
        }
        return String(localized: "→ \(account.maskedName) · desde \(feed.importFrom.formatted(date: .abbreviated, time: .omitted))")
    }
}

/// El logo del banco (de Plaid) o un círculo con su inicial.
struct BankLogo: View {
    let connection: BankConnection
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 36

    var body: some View {
        Group {
            if let data = connection.logo, let image = Self.image(data) {
                image.resizable().scaledToFit()
            } else {
                Text(verbatim: String(connection.institutionName.prefix(1)).uppercased())
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(hex: connection.colorHex) ?? Palette.brand)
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

/// «● Al día · hace 5 min», «● Pide volver a entrar»…
struct BankStatusLine: View {
    let connection: BankConnection
    let mine: Bool
    let syncing: Bool
    let problem: BankServerError?

    var body: some View {
        let (text, color) = state
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
        }
        .font(.footnote)
        .foregroundStyle(Palette.ink2)
        .accessibilityElement(children: .combine)
    }

    private var state: (String, Color) {
        if !mine { return (String(localized: "Conectado con otra cuenta de Chirogra"), Palette.gray) }
        if syncing { return (String(localized: "Trayendo movimientos…"), Palette.brand) }
        if connection.status == .needsLogin { return (String(localized: "Pide volver a entrar"), Palette.warning) }
        if let problem, problem != .busy { return (BankText.message(for: problem), Palette.warning) }
        if connection.history == .fetching { return (String(localized: "El banco está preparando tus movimientos"), Palette.brand) }
        guard let last = connection.lastSyncAt else { return (String(localized: "Sin actualizar todavía"), Palette.gray) }
        return (String(localized: "Al día · \(last.formatted(.relative(presentation: .named)))"), Palette.positive)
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
        case .disabled: String(localized: "El banco no está disponible ahora. Inténtalo más tarde.")
        case .plaid: String(localized: "El banco no respondió. Inténtalo más tarde.")
        case .turnExpired, .server, nil: String(localized: "No se pudo hablar con el servidor de Chirogra.")
        }
    }
}

// MARK: - Conectar

/// La explicación antes de Plaid (la pide Plaid), Iniciar sesión con Apple si hace falta, y la ventana de Plaid (en el
/// iPhone y el iPad, LinkKit; en el Mac, el navegador). Con `reconnect`, el modo «volver a entrar al banco».
struct BankConnectSheet: View {
    let reconnect: BankConnection?
    let onConnected: (BankConnection) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @State private var account = ChirograAccount.shared
    @State private var subscription = SubscriptionStore.shared
    @State private var nonce = ChirograAccount.makeNonce()
    @State private var working = false
    @State private var errorMessage: String?
    @State private var browser: BankServer.LinkToken?
    @State private var plaidRequest: PlaidLinkRequest?
    /// El `link_token` de la última ventana de Plaid (el servidor lo pide al conectar).
    @State private var lastLinkToken: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    point("lock.shield", "Solo lectura", "Chirogra ve los movimientos y el saldo. No mueve dinero, no paga ni transfiere.")
                    point("key", "Tu contraseña no pasa por Chirogra",
                          "La escribes en la ventana de Plaid, el servicio que usan muchas apps de finanzas.")
                    point("icloud", "Los movimientos van a tus libros",
                          "Se guardan en tu iCloud. El servidor de Chirogra solo guarda la llave del banco, cifrada.")
                    point("xmark.circle", "Lo desconectas cuando quieras", "Lo ya traído se queda en tus libros.")
                }
                if let link = ChirograLinks.privacyPolicy {
                    Section { Link("Privacidad", destination: link) }
                }
                Section {
                    if account.isSignedIn || BankServer.testSecret != nil {
                        Button(reconnect == nil ? "Continuar" : "Volver a entrar al banco") { Task { await openPlaid() } }
                            .disabled(working)
                        #if DEBUG
                        if BankServer.testSecret != nil, reconnect == nil {
                            Button("Conectar banco de prueba (sandbox)") { Task { await connectTest() } }.disabled(working)
                        }
                        #endif
                    } else {
                        Text("Para guardar la conexión de tu banco de forma segura, inicia sesión con Apple. Solo se usa para el banco.")
                            .font(.footnote).foregroundStyle(Palette.ink2)
                        SignInWithAppleButton(.signIn) { request in
                            request.requestedScopes = [.email]
                            request.nonce = ChirograAccount.sha256(nonce)
                        } onCompletion: { result in
                            Task { await signedIn(result) }
                        }
                        .frame(height: 44)
                    }
                } footer: {
                    if working { ProgressView() }
                }
            }
            .navigationTitle(reconnect == nil ? "Conectar banco" : "Volver a entrar")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
            }
            .failureAlert($errorMessage)
            .sheet(item: $browser) { token in
                BankBrowserWaitView(token: token) { state in
                    browser = nil
                    Task { await finished(state) }
                }
            }
            .plaidLink($plaidRequest) { publicToken in
                guard let request = lastLinkToken else { return }
                Task {
                    if reconnect != nil { await finished(.reconnected) } else {
                        await connect(linkToken: request, publicToken: publicToken)
                    }
                }
            } onExit: { message in
                if let message { errorMessage = message }
            }
        }
    }

    private func point(_ systemImage: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            IconTile(systemImage: systemImage)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(Palette.ink2)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func signedIn(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let data = credential.identityToken, let token = String(data: data, encoding: .utf8) else {
                errorMessage = String(localized: "Apple no dio los datos para iniciar sesión.")
                return
            }
            working = true
            defer { working = false }
            do {
                try await account.signIn(identityToken: token, nonce: nonce)
            } catch {
                errorMessage = String(localized: "No se pudo iniciar sesión. Inténtalo otra vez.")
            }
            nonce = ChirograAccount.makeNonce()
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled { errorMessage = error.localizedDescription }
        }
    }

    private var companyID: UUID? { try? Bookkeeper(context: modelContext).resolvedCompanyID() }

    private func openPlaid() async {
        working = true
        defer { working = false }
        do {
            #if os(macOS)
            let token = try await BankServer.linkToken(company: companyID, reconnect: reconnect?.serverID, browser: true,
                                                       language: language)
            guard let url = token.url else { throw BankServerError.server }
            NSWorkspace.shared.open(url)
            browser = token
            #else
            let token = try await BankServer.linkToken(company: companyID, reconnect: reconnect?.serverID, browser: false,
                                                       language: language)
            lastLinkToken = token.link_token
            plaidRequest = PlaidLinkRequest(linkToken: token.link_token)
            #endif
        } catch BankServerError.noPlan {
            dismiss()
            subscription.showsPaywall = true
        } catch {
            errorMessage = BankText.message(for: error)
        }
    }

    private var language: String { locale.language.languageCode?.identifier == "en" ? "en" : "es" }

    private func connect(linkToken: String, publicToken: String) async {
        working = true
        defer { working = false }
        do {
            await finished(.connected(try await BankServer.connect(linkToken: linkToken, publicToken: publicToken)))
        } catch {
            errorMessage = BankText.message(for: error)
        }
    }

    #if DEBUG
    private func connectTest() async {
        working = true
        defer { working = false }
        do {
            await finished(.connected(try await BankServer.connectTest(company: companyID)))
        } catch {
            errorMessage = BankText.message(for: error)
        }
    }
    #endif

    private func finished(_ state: BankServer.BrowserState) async {
        let books = Bookkeeper(context: modelContext)
        switch state {
        case .waiting, .cancelled:
            return
        case .reconnected:
            if let reconnect {
                try? books.markBankConnection(reconnect, status: .active)
                await BankFeedSync.shared.sync(reconnect, books: books)
            }
            dismiss()
        case .connected(let result):
            do {
                let connection = try books.addBankConnection(result, environment: BankServer.environment,
                                                             ownerID: BankFeedSync.shared.currentOwner)
                dismiss()
                onConnected(connection)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

extension BankServer.LinkToken: Identifiable {
    var id: String { link_token }
}

/// Mac: Plaid está abierto en el navegador; esta hoja pregunta cada 3 segundos cómo va.
struct BankBrowserWaitView: View {
    let token: BankServer.LinkToken
    let onFinished: (BankServer.BrowserState) -> Void
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
            Text("Termina de conectar en el navegador").font(.headline)
            Text("Cuando Plaid diga que terminaste, vuelve aquí. Chirogra nunca ve tu contraseña.")
                .multilineTextAlignment(.center).foregroundStyle(Palette.ink2)
            if let problem { Text(problem).font(.footnote).foregroundStyle(Palette.warning) }
            HStack {
                Button("Cancelar", role: .cancel) { onFinished(.cancelled) }.keyboardShortcut(.cancelAction)
                if let url = token.url {
                    Button("Abrir otra vez") { openURL(url) }
                }
            }
        }
        .padding(24)
        .frame(minWidth: 360)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { return }
                do {
                    let state = try await BankServer.browserState(linkToken: token.link_token)
                    if case .waiting = state { problem = nil; continue }
                    onFinished(state)
                    return
                } catch {
                    // Un fallo suelto no corta la espera.
                    problem = BankText.message(for: error)
                }
            }
        }
    }

    private func openURL(_ url: URL) {
        #if canImport(AppKit)
        NSWorkspace.shared.open(url)
        #endif
    }
}

// MARK: - Elegir las cuentas

/// Cada cuenta del banco y adónde va en los libros (una que ya existe, una nueva o ninguna), y desde qué día.
struct BankFeedMappingView: View {
    let connection: BankConnection
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @State private var choices: [UUID: Choice] = [:]
    @State private var dates: [UUID: Date] = [:]
    @State private var feeds: [BankFeed] = []
    @State private var errorMessage: String?

    enum Choice: Hashable {
        case skip
        case new
        case account(UUID)
    }

    var body: some View {
        Form {
            ForEach(feeds) { feed in
                Section {
                    Picker("Va a", selection: binding(feed)) {
                        ForEach(candidates(for: feed)) { account in
                            Text(verbatim: account.maskedName).tag(Choice.account(account.id))
                        }
                        Text("Crear cuenta nueva").tag(Choice.new)
                        Text("No traer").tag(Choice.skip)
                    }
                    if choices[feed.id] != .skip {
                        DatePicker("Traer desde", selection: dateBinding(feed), displayedComponents: .date)
                    }
                } header: {
                    Text(verbatim: feed.displayName)
                } footer: {
                    if let balance = feed.currentBalance {
                        Text("Saldo según el banco: \(Money(minorUnits: balance).formatted())")
                    }
                }
            }
        }
        .navigationTitle(connection.institutionName)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Listo") { save() } }
            ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
        }
        .failureAlert($errorMessage)
        .onAppear(perform: load)
    }

    private func candidates(for feed: BankFeed) -> [Account] {
        let subtype: AccountSubtype = feed.isCreditCard ? .creditCard : .bank
        return accounts.filter { $0.subtype == subtype && !$0.isArchived }
    }

    private func binding(_ feed: BankFeed) -> Binding<Choice> {
        Binding(get: { choices[feed.id] ?? .skip }, set: { choice in
            choices[feed.id] = choice
            if case .account(let id) = choice, let account = accounts.first(where: { $0.id == id }) {
                dates[feed.id] = (try? Bookkeeper(context: modelContext).suggestedImportStart(for: account)) ?? feed.importFrom
            }
        })
    }

    private func dateBinding(_ feed: BankFeed) -> Binding<Date> {
        Binding(get: { dates[feed.id] ?? feed.importFrom }, set: { dates[feed.id] = $0 })
    }

    private func load() {
        let books = Bookkeeper(context: modelContext)
        feeds = (try? books.bankFeeds(of: connection)) ?? []
        for feed in feeds where choices[feed.id] == nil {
            if let id = feed.accountID {
                choices[feed.id] = .account(id)
            } else if let suggested = try? books.suggestedLedgerAccount(for: feed) {
                choices[feed.id] = .account(suggested.id)
                dates[feed.id] = (try? books.suggestedImportStart(for: suggested)) ?? feed.importFrom
            } else {
                choices[feed.id] = .new
            }
            if dates[feed.id] == nil { dates[feed.id] = feed.importFrom }
        }
    }

    private func save() {
        let books = Bookkeeper(context: modelContext)
        do {
            for feed in feeds {
                let date = dates[feed.id] ?? feed.importFrom
                switch choices[feed.id] ?? .skip {
                case .skip: try books.setBankFeed(feed, account: nil, importFrom: date)
                case .new: try books.setBankFeed(feed, account: books.createLedgerAccount(for: feed), importFrom: date)
                case .account(let id): try books.setBankFeed(feed, account: books.account(id: id), importFrom: date)
                }
            }
            dismiss()
            Task { await BankFeedSync.shared.sync(connection, books: Bookkeeper(context: modelContext)) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#if DEBUG
/// Pruebas en el simulador sin tocar: `-qa.bancoPrueba <secreto> -qa.bancoConectar 1` conecta el banco de prueba de
/// Plaid (sandbox), ata cada cuenta a la sugerida (o a una nueva), desde hace 90 días, y sincroniza.
enum QABankFeeds {
    static func run(context: ModelContext, mapping: Binding<BankConnection?>) async {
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
