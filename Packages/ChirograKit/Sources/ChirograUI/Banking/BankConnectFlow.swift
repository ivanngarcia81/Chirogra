import AuthenticationServices
import ChirograCore
import ChirograData
import StoreKit
import SwiftData
import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

// MARK: - Conectar un banco (canvas «Chirogra — 1.5», página 1)
//
// Una sola hoja que cambia de paso: «Conecta tu banco» (qué hace y qué no; lo pide Plaid) → la hoja de planes si el
// plan no trae el banco → Iniciar sesión con Apple si este aparato no tiene sesión → la ventana de Plaid (LinkKit en el
// iPhone y el iPad; en el Mac, el navegador, con la hoja que espera) → «Elige las cuentas» → «Trayendo tus
// movimientos…» y cuántos llegaron. Los fallos, en media hoja («No se conectó ningún banco», «Sin conexión»…).

/// Qué salió mal al conectar (canvas `ConectarAviso`).
enum BankConnectProblem: Equatable {
    /// La ventana de Plaid se cerró antes de terminar.
    case cancelled
    case offline
    /// El banco (o Plaid) no respondió; con el nombre del banco si se sabe.
    case bankDown(String?)
    /// El banco no compartió ninguna cuenta de cheques, ahorro o tarjeta.
    case noAccounts(String)
    /// Ya están todos los bancos que admite el plan.
    case limit
    /// Falló el servidor de Chirogra: no es el internet ni el banco (canvas `ErrorServidor`).
    case server
    /// Revisión 3: conectó muchos bancos nuevos en 30 días. Volver a intentarlo ahora no sirve: hay que esperar.
    case connectionsLimit
    /// Durante la prueba gratis ya conectó los bancos que admite: como `connectionsLimit`, con su texto.
    case trialLimit
    /// Revisión 3: ese banco ya está conectado (o pide volver a entrar): mejor «Volver a entrar» que conectarlo otra vez,
    /// que repetiría el historial y Plaid cobraría los dos.
    case alreadyConnected(BankConnection)
    case other(String)
}

/// Qué hacer cuando Plaid termina bien una ventana: en el iPhone y el iPad, LinkKit; en el Mac, el navegador, con el
/// servidor que no canjea (`BankServer.BrowserState.linked`). Lo mismo en los dos.
enum BankLinkNext: Equatable {
    /// Era una ventana para volver a entrar a este banco (o elegir otras cuentas, o dar permiso para extractos).
    case reconnected(BankConnection)
    /// Revisión 3: ese banco ya está conectado. Sin canjear el `public_token` no se crea otra conexión (Plaid recomienda
    /// mirarlo antes de canjearlo).
    case alreadyConnected(BankConnection)
    /// Un banco nuevo: el servidor canjea el `public_token` (`BankServer.connect`).
    case connect(linkToken: String, publicToken: String)

    /// `connections`: los bancos vivos que esta cuenta de Chirogra puede tocar; `feeds`, sus cuentas.
    static func after(_ success: PlaidLinkSuccess, linkToken: String, updating: BankConnection?,
                      connections: [BankConnection], feeds: [BankFeed]) -> BankLinkNext {
        if let updating { return .reconnected(updating) }
        if let existing = BankFeedRules.existingConnection(institution: success.institution, masks: success.masks,
                                                          connections: connections, feeds: feeds) {
            return .alreadyConnected(existing)
        }
        return .connect(linkToken: linkToken, publicToken: success.publicToken)
    }
}

struct BankConnectFlow: View {
    /// «Volver a entrar» de un banco que lo pide: directo a Plaid, sin explicación ni cuentas.
    let reconnect: BankConnection?
    /// «Iniciar sesión en este iPad» (canvas `AppleAparato`): solo la sesión, para tocar los bancos que ya llegan por
    /// iCloud; luego se actualizan.
    var signInOnly = false
    /// «Elegir otras cuentas» de un banco ya conectado (canvas 5.3): Plaid para compartir más cuentas y «Elige las cuentas
    /// nuevas» solo con ellas.
    var newAccountsFor: BankConnection? = nil
    /// «Dar permiso para extractos» de un banco conectado antes de ellos (canvas 1.5, página 3): Plaid en modo actualizar
    /// con los extractos; al terminar se cierra.
    var statementsFor: BankConnection? = nil
    /// «Gestionar bancos» desde el aviso del tope.
    var onManageBanks: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @State private var account = ChirograAccount.shared
    @State private var subscription = SubscriptionStore.shared
    @State private var step: Step = .explain
    @State private var working = false
    @State private var appleFailed = false
    @State private var plaidRequest: PlaidLinkRequest?
    /// El `link_token` de la última ventana de Plaid (el servidor lo pide al conectar).
    @State private var lastLinkToken: String?
    /// Cuentas del banco que ya había antes de «Elegir otras cuentas»: las demás son las nuevas.
    @State private var feedsBefore: Set<UUID> = []
    /// Revisión de Apple: el código de prueba de las notas para el revisor. Se manda al servidor justo antes de abrir
    /// Plaid (hace falta la sesión de Apple): desde entonces esa cuenta conecta bancos de prueba.
    @State private var reviewCode: String?
    @State private var reviewCodeError: String?
    /// Revisión 3: el banco que ya estaba conectado y en el que se vuelve a entrar en vez de conectarlo otra vez.
    @State private var relogin: BankConnection?

    /// El banco ya conectado en el que se entra con Plaid (volver a entrar, otras cuentas, extractos), si alguno.
    private var updating: BankConnection? { reconnect ?? relogin }

    init(reconnect: BankConnection? = nil, signInOnly: Bool = false, newAccountsFor: BankConnection? = nil,
         statementsFor: BankConnection? = nil, onManageBanks: (() -> Void)? = nil) {
        self.reconnect = reconnect ?? newAccountsFor ?? statementsFor
        self.signInOnly = signInOnly
        self.newAccountsFor = newAccountsFor
        self.statementsFor = statementsFor
        self.onManageBanks = onManageBanks
        var first: Step = signInOnly ? .apple : reconnect == nil && newAccountsFor == nil && statementsFor == nil ? .explain : .opening
        #if DEBUG
        if reconnect == nil, !signInOnly, let qa = QABankConnect.firstStep { first = qa }
        if first == .opening, reconnect == nil, BankServer.testSecret == nil { first = .explain }
        _appleFailed = State(initialValue: UserDefaults.standard.string(forKey: "qa.bancoPaso") == "appleError")
        #endif
        _step = State(initialValue: first)
    }

    enum Step: Equatable {
        /// Abriendo Plaid sin explicación («Volver a entrar»).
        case opening
        case explain, plans, apple
        /// Mac: Plaid está abierto en el navegador.
        case browser(link: String, url: URL?)
        case accounts(BankConnection)
        /// Solo las cuentas nuevas de un banco ya conectado.
        case newAccounts(BankConnection, Set<UUID>)
        case fetching(BankConnection)
        case problem(BankConnectProblem)
        /// «Importar CSV u OFX» desde un aviso (el banco no responde, falló el servidor): mientras tanto, un archivo.
        case importFile

        /// Mac: «Cancelar» en la fila de botones (antes de conectar y al elegir las cuentas). En los demás, el paso trae su
        /// propia salida («Ahora no», «Más tarde», «Seguir en Banca»).
        var cancelsInFooter: Bool {
            switch self {
            case .explain, .plans, .browser, .accounts, .newAccounts: true
            default: false
            }
        }

        /// Mac (canvas `MacHoja`): «Elige las cuentas» y los planes, a 760 de ancho (la tabla y los tres planes en fila).
        var isWide: Bool {
            switch self {
            case .plans, .accounts, .newAccounts: true
            default: false
            }
        }

        /// Media hoja en el iPhone (canvas: Apple y los avisos empiezan a media pantalla).
        var isCompact: Bool {
            switch self {
            case .apple, .problem: true
            default: false
            }
        }
    }

    var body: some View {
        NavigationStack {
            content
                #if os(macOS)
                // En la hoja del Mac no hay barra arriba: sin esto, el icono tocaba el borde.
                .safeAreaPadding(.top, 20)
                #endif
                #if os(macOS)
                // Mac (canvas `MacHoja`): «Cancelar» va en la fila de botones de abajo, junto a la acción, en los pasos
                // donde cancelar tiene sentido; Esc cierra la hoja siempre.
                .environment(\.bankSheetCancel, step.cancelsInFooter ? { close() } : nil)
                .onExitCommand { close() }
                #endif
                .toolbar {
                    #if os(iOS)
                    // Importar trae sus propios botones.
                    if step != .importFile {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancelar", systemImage: "xmark") { close() }.headerButton()
                        }
                    }
                    #endif
                    if step == .plans {
                        ToolbarItem(placement: .principal) { Text("Planes").font(.headline) }
                    }
                }
                .inlineTitle()
        }
        #if os(iOS)
        .presentationDetents(step.isCompact ? [.medium] : [.large])
        #else
        // «Conecta tu banco» a la medida de lo que dice (canvas `MacHoja`): con 560 sobraba media hoja.
        .frame(minWidth: step.isWide ? 760 : 460, idealWidth: step.isWide ? 760 : 520,
               minHeight: step.isCompact ? 360 : step == .explain ? 480 : step == .plans ? 380 : step.isWide ? 420 : 560,
               idealHeight: step.isCompact ? 380 : step == .explain ? 490 : step == .plans ? 380 : step.isWide ? 480 : 680)
        #endif
        .interactiveDismissDisabled(working)
        .plaidLink($plaidRequest) { success in
            guard let link = lastLinkToken else { return }
            Task { await linked(success, linkToken: link) }
        } onExit: { message, institution in
            step = message == nil ? .problem(.cancelled) : .problem(.bankDown(institution))
        }
        .task {
            // «Volver a entrar»: sin la explicación (la persona ya conectó este banco).
            if step == .opening { await advance(fromExplain: true) }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .opening:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Palette.background)
        case .explain:
            BankExplainStep(working: working, reviewCode: $reviewCode, reviewCodeError: $reviewCodeError) {
                Task { await advance(fromExplain: true) }
            }
        case .plans:
            BankPlansView(origin: .connect) { Task { await advance(fromExplain: true) } }
        case .apple:
            BankAppleStep(forDevice: signInOnly, failed: appleFailed, working: working, onToken: { token, nonce in
                Task { await signIn(token: token, nonce: nonce) }
            }, onFailure: { appleFailed = true }, onLater: close)
        case .browser(let link, let url):
            BankBrowserStep(link: link, url: url) { state in Task { await browserFinished(state) } } onFailed: { error in
                // La ventana ya no existe en el servidor (caducó o ya terminó): como si se hubiera cerrado.
                if case .notFound = error as? BankServerError {
                    withAnimation { step = .problem(.cancelled) }
                } else {
                    fail(error)
                }
            }
        case .accounts(let connection):
            BankAccountsChoiceView(connection: connection) {
                BankFeedSync.shared.fetchFirstHistory(connection, context: modelContext)
                withAnimation { step = .fetching(connection) }
            }
        case .newAccounts(let connection, let feeds):
            BankAccountsChoiceView(connection: connection, only: feeds) { Task { await newAccountsSaved(connection, feeds: feeds) } }
        case .fetching(let connection):
            BankFetchingStep(connection: connection, onDone: close)
        case .problem(let problem):
            BankProblemStep(problem: problem, banksLimit: banksLimit, primary: { primary(for: problem) },
                            secondary: { secondary(for: problem) })
        case .importFile:
            BankImportView(initialFile: nil)
        }
    }

    private var banksLimit: Int { subscription.plan == .accountant ? 25 : 10 }

    private func close() {
        plaidRequest = nil
        dismiss()
    }

    // MARK: Pasos

    /// Lo siguiente que falta: el plan con banco, la sesión de Apple y, con las dos cosas, la ventana de Plaid. Las
    /// pruebas de la app Debug (`-qa.bancoPrueba`) no necesitan ni plan ni sesión.
    private func advance(fromExplain: Bool) async {
        let testing = BankServer.testSecret != nil
        if !testing, !subscription.includesBank, subscription.status != .notConfigured {
            withAnimation { step = .plans }
        } else if !testing, !account.isSignedIn {
            withAnimation { step = .apple }
        } else {
            await openPlaid()
        }
    }

    private func signIn(token: String, nonce: String) async {
        working = true
        defer { working = false }
        do {
            try await account.signIn(identityToken: token, nonce: nonce)
            appleFailed = false
            BankPush.start()
            Task { await BankPush.sendToken() }
            if signInOnly {
                dismiss()
                await BankFeedSync.shared.syncAll(context: modelContext)
            } else {
                await openPlaid()
            }
        } catch {
            appleFailed = true
        }
    }

    private var companyID: UUID? { try? Bookkeeper(context: modelContext).resolvedCompanyID() }
    private var language: String { locale.language.languageCode?.identifier == "en" ? "en" : "es" }

    private func openPlaid() async {
        working = true
        defer { working = false }
        if let newAccountsFor {
            feedsBefore = Set(((try? Bookkeeper(context: modelContext).bankFeeds(of: newAccountsFor)) ?? []).map(\.id))
        }
        do {
            if let code = reviewCode, updating == nil {
                do {
                    try await BankServer.useReviewCode(code)
                    reviewCode = nil
                } catch let error as BankServerError where error == .reviewCode || error == .reviewHasBanks {
                    // De vuelta a «Conecta tu banco», con el aviso debajo del código, para corregirlo o seguir sin él.
                    reviewCode = nil
                    reviewCodeError = BankText.message(for: error)
                    withAnimation { step = .explain }
                    return
                }
            }
            #if DEBUG
            // `-qa.bancoSinVentana 1`: el banco de prueba de Plaid sin su ventana (en el simulador no se puede escribir en ella).
            if updating == nil, BankServer.testSecret != nil, UserDefaults.standard.bool(forKey: "qa.bancoSinVentana") {
                await finishedConnecting(try await BankServer.connectTest(company: companyID))
                return
            }
            #endif
            #if os(macOS)
            let token = try await BankServer.linkToken(company: companyID, reconnect: updating?.serverID,
                                                       newAccounts: newAccountsFor != nil, statements: statementsFor != nil,
                                                       browser: true, language: language)
            guard let url = token.url else { throw BankServerError.server }
            NSWorkspace.shared.open(url)
            withAnimation { step = .browser(link: token.link_token, url: url) }
            #else
            let token = try await BankServer.linkToken(company: companyID, reconnect: updating?.serverID,
                                                       newAccounts: newAccountsFor != nil, statements: statementsFor != nil,
                                                       browser: false, language: language)
            lastLinkToken = token.link_token
            plaidRequest = PlaidLinkRequest(linkToken: token.link_token)
            #endif
        } catch {
            fail(error)
        }
    }

    private func fail(_ error: Error) {
        let problem: BankConnectProblem
        switch error as? BankServerError {
        case .noPlan:
            withAnimation { step = .plans }
            return
        case .notSignedIn:
            account.forget()
            withAnimation { step = .apple }
            return
        case .offline: problem = .offline
        case .limit: problem = .limit
        case .connectionsLimit: problem = .connectionsLimit
        case .trialLimit: problem = .trialLimit
        case .plaid: problem = .bankDown(nil)
        // Al servidor le faltan las llaves de Plaid: no es el banco (build 75, el usuario vio «El banco no responde»).
        case .disabled: problem = .server
        default: problem = .server
        }
        withAnimation { step = .problem(problem) }
    }

    private func connect(linkToken: String, publicToken: String) async {
        working = true
        defer { working = false }
        do {
            await finishedConnecting(try await BankServer.connect(linkToken: linkToken, publicToken: publicToken))
        } catch {
            fail(error)
        }
    }

    private func finishedConnecting(_ result: PlaidConnectResult) async {
        let books = Bookkeeper(context: modelContext)
        do {
            let connection = try books.addBankConnection(result, environment: BankServer.environment,
                                                         ownerID: BankFeedSync.shared.currentOwner)
            if try books.bankFeeds(of: connection).isEmpty {
                // Sin cuentas que sirvan: no se deja conectado (Plaid lo cobraría sin traer nada).
                try? await BankFeedSync.shared.disconnect(connection, books: books)
                withAnimation { step = .problem(.noAccounts(connection.institutionName)) }
            } else {
                withAnimation { step = .accounts(connection) }
            }
        } catch {
            withAnimation { step = .problem(.other(error.localizedDescription)) }
        }
    }

    /// Plaid terminó bien (iPhone: LinkKit; Mac: el navegador, con el servidor que no canjea): volver a entrar, avisar
    /// de que ese banco ya está conectado (con los bancos que esta cuenta de Chirogra puede tocar) o conectarlo.
    private func linked(_ success: PlaidLinkSuccess, linkToken: String) async {
        let books = Bookkeeper(context: modelContext)
        let live = ((try? books.bankConnections()) ?? []).filter { BankFeedSync.shared.isMine($0) }
        switch BankLinkNext.after(success, linkToken: linkToken, updating: updating, connections: live,
                                  feeds: (try? books.bankFeeds()) ?? []) {
        case .reconnected(let connection): await reconnected(connection)
        case .alreadyConnected(let existing): withAnimation { step = .problem(.alreadyConnected(existing)) }
        case .connect(let link, let publicToken): await connect(linkToken: link, publicToken: publicToken)
        }
    }

    private func reconnected(_ connection: BankConnection) async {
        let books = Bookkeeper(context: modelContext)
        try? books.markBankConnection(connection, status: .active)
        if newAccountsFor != nil {
            await newAccountsShared(connection, books: books)
            return
        }
        dismiss()
        await BankFeedSync.shared.sync(connection, books: books)
    }

    /// Plaid terminó «Elegir otras cuentas»: una sincronización trae las cuentas que ahora comparte el banco y quedan
    /// como nuevas las que no estaban. Sin ninguna nueva, se cierra.
    private func newAccountsShared(_ connection: BankConnection, books: Bookkeeper) async {
        withAnimation { step = .opening }
        await BankFeedSync.shared.sync(connection, books: books)
        let new = Set(((try? books.bankFeeds(of: connection)) ?? []).map(\.id)).subtracting(feedsBefore)
        if new.isEmpty {
            await BankFeedSync.shared.markAccountsSeen(connection)
            dismiss()
        } else {
            withAnimation { step = .newAccounts(connection, new) }
        }
    }

    /// «Listo» en «Elige las cuentas nuevas»: si se trae alguna, se vuelve a traer el historial del banco (lo de la cuenta
    /// nueva quedó atrás en la sincronización anterior; lo demás, la app lo salta).
    private func newAccountsSaved(_ connection: BankConnection, feeds: Set<UUID>) async {
        let books = Bookkeeper(context: modelContext)
        let brought = ((try? books.bankFeeds(of: connection)) ?? []).contains { feeds.contains($0.id) && $0.accountID != nil }
        guard brought else {
            await BankFeedSync.shared.markAccountsSeen(connection)
            dismiss()
            return
        }
        withAnimation { step = .fetching(connection) }
        await BankFeedSync.shared.restart(connection, accountsSeen: true, books: books)
        BankFeedSync.shared.fetchFirstHistory(connection, context: modelContext)
    }

    private func browserFinished(_ state: BankServer.BrowserState) async {
        switch state {
        case .waiting: return
        case .cancelled: withAnimation { step = .problem(.cancelled) }
        case .reconnected: if let updating { await reconnected(updating) }
        case .linked(let success):
            // El `link_token` de esta ventana, para «conectar»; mientras, sin «Cancelar» (el servidor está canjeando).
            guard case .browser(let link, _) = step else { return }
            withAnimation { step = .opening }
            await linked(success, linkToken: link)
        // El servidor de antes ya lo canjeó.
        case .connected(let result): await finishedConnecting(result)
        }
    }

    // MARK: Avisos

    private func primary(for problem: BankConnectProblem) {
        switch problem {
        case .cancelled, .bankDown, .noAccounts, .offline, .server, .other:
            Task { await advance(fromExplain: true) }
        case .limit:
            close()
            onManageBanks?()
        case .connectionsLimit, .trialLimit:
            close()
        case .alreadyConnected(let existing):
            relogin = existing
            withAnimation { step = .opening }
            Task { await openPlaid() }
        }
    }

    private func secondary(for problem: BankConnectProblem) {
        switch problem {
        case .limit: withAnimation { step = .plans }
        case .bankDown, .server, .connectionsLimit, .trialLimit: withAnimation { step = .importFile }
        default: close()
        }
    }

}

#if DEBUG
/// QA del camino de conectar: `-qa.bancoPaso explica|planes|apple|appleError|cancelado|sinInternet|banco|sinCuentas|tope|topePrueba`
/// abre la hoja en ese paso (Banca la abre sola con `-qa.bancoFlujo 1`).
enum QABankConnect {
    static var opensFlow: Bool { UserDefaults.standard.bool(forKey: "qa.bancoFlujo") }

    static var firstStep: BankConnectFlow.Step? {
        switch UserDefaults.standard.string(forKey: "qa.bancoPaso") {
        case "explica": .explain
        case "planes": .plans
        case "apple", "appleError": .apple
        // Con `-qa.bancoPrueba` y `-qa.bancoSinVentana 1`: conecta First Platypus y sigue a «Elige las cuentas».
        case "conectar": .opening
        case "cancelado": .problem(.cancelled)
        case "sinInternet": .problem(.offline)
        case "banco": .problem(.bankDown("Ribera Bank"))
        case "sinCuentas": .problem(.noAccounts("Ribera Bank"))
        case "tope": .problem(.limit)
        case "topePrueba": .problem(.trialLimit)
        case "servidor": .problem(.server)
        default: nil
        }
    }
}
#endif

// MARK: - Piezas de las hojas

/// La pieza de abajo de cada paso: una nota centrada, el botón principal de vidrio a todo el ancho y, si hay, un enlace
/// debajo (canvas: «Al continuar se abre la ventana de Plaid…» · «Continuar»).
struct BankSheetFooter<Secondary: View>: View {
    var note: String? = nil
    let title: String
    var working = false
    var disabled = false
    let action: () -> Void
    @ViewBuilder var secondary: Secondary

    #if os(macOS)
    @Environment(\.bankSheetCancel) private var cancel
    #endif

    var body: some View {
        #if os(macOS)
        // Mac (canvas `MacHoja`): la nota a la izquierda y los botones en fila a la derecha, con Retorno en el principal.
        HStack(spacing: 8) {
            if let note {
                Text(note).font(.subheadline).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            // Los botones no se cortan: si falta sitio, la nota baja de línea.
            HStack(spacing: 8) {
                secondary
                if let cancel {
                    Button("Cancelar", action: cancel)
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
                        .keyboardShortcut(.cancelAction)
                }
                Button(action: action) {
                    HStack(spacing: 6) {
                        if working { ProgressView().controlSize(.small) }
                        Text(title)
                    }
                }
                .buttonStyle(.primaryCompact)
                .keyboardShortcut(.defaultAction)
                .disabled(working || disabled)
            }
            .fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Palette.background)
        #else
        VStack(spacing: 10) {
            if let note {
                Text(note).font(.footnote).foregroundStyle(Palette.ink2).multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
            Button(action: action) {
                HStack(spacing: 8) {
                    if working { ProgressView().controlSize(.small) }
                    Text(title)
                }
            }
            .buttonStyle(.primary)
            .disabled(working || disabled)
            secondary
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.bottom, 8)
        .padding(.top, 8)
        .background(Palette.background)
        #endif
    }
}

extension EnvironmentValues {
    /// Mac: cerrar la hoja de conectar desde la fila de botones (`BankSheetFooter`); `nil` en los pasos sin «Cancelar».
    @Entry var bankSheetCancel: (() -> Void)? = nil
}

extension BankSheetFooter where Secondary == EmptyView {
    init(note: String? = nil, title: String, working: Bool = false, disabled: Bool = false, action: @escaping () -> Void) {
        self.init(note: note, title: title, working: working, disabled: disabled, action: action) { EmptyView() }
    }
}

/// Enlace de texto en Tinta bajo el botón principal («Ahora no», «Más tarde»).
struct BankSheetLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        #if os(macOS)
        Button(title, action: action)
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
        #else
        Button(title, action: action)
            .buttonStyle(.plain)
            .foregroundStyle(Palette.brand)
            .frame(minHeight: Metrics.target)
        #endif
    }
}

/// Tarjeta de las hojas: fondo de grupo con el radio de las listas (24 pt en iPhone e iPad).
extension View {
    func bankCard() -> some View {
        background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }
}

/// Cuadro de icono grande de las hojas (48 pt, radio 13).
struct BankSheetTile: View {
    let systemImage: String
    var foreground: Color = Palette.onBrandFill
    var background: Color = Palette.brandFill
    @ScaledMetric(relativeTo: .title) private var side: CGFloat = 48

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: side * 0.5, weight: .medium))
            .foregroundStyle(foreground)
            .frame(width: side, height: side)
            .background(background, in: RoundedRectangle(cornerRadius: side * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Barra que va y viene mientras Plaid prepara el historial (canvas `.bar`). Quieta con «Reducir movimiento».
struct BankIndeterminateBar: View {
    let label: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            GeometryReader { proxy in
                let phase = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                let width = proxy.size.width * 0.38
                Capsule().fill(Palette.surface2)
                    .overlay(alignment: .leading) {
                        Capsule().fill(Palette.brand).frame(width: width)
                            .offset(x: reduceMotion ? proxy.size.width * 0.31 : -width + (proxy.size.width + width) * phase)
                    }
                    .clipShape(Capsule())
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

// MARK: - «Conecta tu banco» (canvas `Explica`)

private struct BankExplainStep: View {
    let working: Bool
    @Binding var reviewCode: String?
    @Binding var reviewCodeError: String?
    let onContinue: () -> Void
    @State private var askingCode = false
    @State private var typedCode = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                #if os(macOS)
                // Mac (canvas `MacHoja`): el icono a la izquierda del título.
                HStack(alignment: .top, spacing: 14) {
                    BankSheetTile(systemImage: "link")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Conecta tu banco").font(.title3.bold()).foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("Tus movimientos llegan solos a «Por revisar». Antes de seguir, esto es lo que hace Chirogra y lo que no.")
                            .foregroundStyle(Palette.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 20)
                #else
                VStack(alignment: .leading, spacing: 6) {
                    BankSheetTile(systemImage: "link").padding(.bottom, 6)
                    Text("Conecta tu banco").font(.title.bold()).foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Tus movimientos llegan solos a «Por revisar». Antes de seguir, esto es lo que hace Chirogra y lo que no.")
                        .font(.subheadline).foregroundStyle(Palette.ink2)
                }
                .padding(.horizontal, 24)
                #endif

                VStack(alignment: .leading, spacing: 0) {
                    point("eye", "Solo lectura", "Chirogra ve tus movimientos y tu saldo. No mueve dinero ni paga nada.", first: true)
                    point("lock", "Tu contraseña no pasa por Chirogra",
                          "La escribes en la ventana de Plaid, el servicio que conecta con tu banco. Chirogra no la ve.")
                    point("icloud", "Qué se guarda y dónde",
                          "Los movimientos van a tus libros, en tu iCloud. El servidor de Chirogra solo guarda la llave del banco, cifrada.")
                    point("powerplug", "Te desconectas cuando quieras", "Lo que ya llegó se queda en tus libros.")
                }
                .bankCard()
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 18)

                if let link = ChirograLinks.privacyPolicy {
                    Link("Cómo cuida Chirogra tu privacidad", destination: link)
                        .font(.footnote).tint(Palette.brand)
                        .padding(.horizontal, 32).padding(.top, 10)
                }
                #if os(macOS)
                reviewCodeLink
                    .padding(.horizontal, 32).padding(.top, 8)
                #endif
            }
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            #if os(macOS)
            BankSheetFooter(note: String(localized: "Al continuar se abre la ventana de Plaid para elegir tu banco."),
                            title: String(localized: "Continuar"), working: working, action: onContinue)
            #else
            // En el iPhone y el iPad, debajo de «Continuar»: al final de lo de arriba quedaba medio tapado por el pie
            // hasta bajar (en inglés, QA del 8-dic), y es lo que tiene que encontrar el revisor de Apple.
            BankSheetFooter(note: String(localized: "Al continuar se abre la ventana de Plaid para elegir tu banco."),
                            title: String(localized: "Continuar"), working: working, action: onContinue) {
                reviewCodeLink
            }
            #endif
        }
        .alert("Código de prueba", isPresented: $askingCode) {
            TextField("Código", text: $typedCode)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
            Button("Cancelar", role: .cancel) {}
            Button("Usar") {
                let code = typedCode.trimmingCharacters(in: .whitespacesAndNewlines)
                reviewCode = code.isEmpty ? nil : code
                reviewCodeError = nil
            }
        } message: {
            Text("Con él conectas un banco de prueba de Plaid, no el tuyo.")
        }
    }

    /// Revisión de Apple (decisión del usuario, 6-dic): el revisor escribe aquí el código de las notas para Apple y
    /// conecta un banco de prueba de Plaid. Para todos los demás es solo un enlace discreto.
    /// En el Mac, a la izquierda bajo el enlace de privacidad; en el iPhone y el iPad, centrado en el pie.
    private var reviewCodeLink: some View {
        #if os(macOS)
        let alignment = HorizontalAlignment.leading
        #else
        let alignment = HorizontalAlignment.center
        #endif
        return VStack(alignment: alignment, spacing: 4) {
            Button {
                typedCode = reviewCode ?? ""
                askingCode = true
            } label: {
                if reviewCode != nil {
                    Label("Código de prueba listo", systemImage: "checkmark")
                } else {
                    Text("¿Tienes un código de prueba?")
                }
            }
            .buttonStyle(.plain)
            .font(.footnote)
            .foregroundStyle(Palette.brand)
            #if os(iOS)
            // El mínimo de Apple para tocar (revisión 3: tenía 32).
            .frame(minHeight: Metrics.target)
            .contentShape(Rectangle())
            #endif
            if let reviewCodeError {
                Text(reviewCodeError).font(.footnote).foregroundStyle(Palette.negative)
                    .fixedSize(horizontal: false, vertical: true)
                    #if os(iOS)
                    .multilineTextAlignment(.center)
                    #endif
            }
        }
        // El aviso aparece al volver de Plaid, sin que la persona toque nada: VoiceOver lo lee (revisión 3).
        .onChange(of: reviewCodeError, initial: true) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
    }

    private func point(_ systemImage: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey, first: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .regular))
                .foregroundStyle(Palette.brand)
                .frame(width: 26)
                .padding(.top, 13)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                Text(detail).font(.subheadline).foregroundStyle(Palette.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            .padding(.trailing, 16)
            .overlay(alignment: .top) { if !first { Rectangle().fill(Palette.separator).frame(height: 0.5) } }
        }
        .padding(.leading, 16)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Iniciar sesión con Apple (canvas `Apple`)

private struct BankAppleStep: View {
    /// «Inicia sesión en este iPhone» (para tocar los bancos que ya llegan por iCloud) en lugar de «para conectar».
    var forDevice = false
    let failed: Bool
    let working: Bool
    let onToken: (_ token: String, _ nonce: String) -> Void
    let onFailure: () -> Void
    let onLater: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var nonce = ChirograAccount.makeNonce()

    private var device: String { ChirograAccount.deviceKind }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 6) {
                    BankSheetTile(systemImage: "checkmark.shield", foreground: Palette.ink, background: Palette.surface2)
                    Text(forDevice ? String(localized: "Inicia sesión en este \(device)") : String(localized: "Inicia sesión para conectar"))
                        .font(.title2.bold()).foregroundStyle(Palette.ink)
                        .padding(.top, 8).accessibilityAddTraits(.isHeader)
                    Text(forDevice ? String(localized: "Para actualizar tus bancos y cambiar sus ajustes desde aquí.")
                         : String(localized: "Para guardar la conexión de tu banco de forma segura."))
                        .font(.body).foregroundStyle(Palette.ink)
                    Text(forDevice
                         ? String(localized: "Usa el mismo Apple ID con el que conectaste el banco. Tus movimientos ya llegan por iCloud; esto no cambia tus libros.")
                         : String(localized: "Se hace una vez en este \(device). Tus libros siguen en tu iCloud; si no usas el banco, Chirogra sigue sin cuenta."))
                        .font(.footnote).foregroundStyle(Palette.ink2)
                    if failed {
                        Label("No se pudo iniciar sesión. Inténtalo otra vez.", systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(Palette.negative).padding(.top, 6)
                            .accessibilityAddTraits(.isStaticText)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 0) {
                SignInWithAppleButton(.signIn) { request in
                    request.requestedScopes = [.email]
                    request.nonce = ChirograAccount.sha256(nonce)
                } onCompletion: { result in
                    switch result {
                    case .success(let authorization):
                        if let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                           let data = credential.identityToken, let token = String(data: data, encoding: .utf8) {
                            onToken(token, nonce)
                        } else {
                            onFailure()
                        }
                        nonce = ChirograAccount.makeNonce()
                    case .failure(let error):
                        if (error as? ASAuthorizationError)?.code != .canceled { onFailure() }
                    }
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: 54)
                .clipShape(Capsule())
                .disabled(working)
                .overlay { if working { ProgressView().tint(colorScheme == .dark ? .black : .white) } }
                BankSheetLink(title: String(localized: "Ahora no"), action: onLater)
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.bottom, 8)
        }
        .background(Palette.background)
    }
}

// MARK: - Mac: Plaid en el navegador (canvas `MacEsperando`)

/// Plaid está abierto en el navegador; esta hoja pregunta cada 3 segundos cómo va.
private struct BankBrowserStep: View {
    let link: String
    let url: URL?
    let onFinished: (BankServer.BrowserState) -> Void
    /// Un fallo que no se arregla esperando (el tope de bancos, la ventana ya no existe, Plaid): termina la espera.
    let onFailed: (Error) -> Void
    @State private var problem: String?
    @Environment(\.bankSheetCancel) private var cancel

    var body: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            ProgressView().controlSize(.large).padding(.bottom, 6)
            Text("Termina de conectar en el navegador").font(.title2.bold()).foregroundStyle(Palette.ink)
            Text("Se abrió la ventana de Plaid en tu navegador. Cuando termines allí, vuelve aquí: Chirogra sigue solo.")
                .font(.body).foregroundStyle(Palette.ink2)
            if let problem { Text(problem).font(.footnote).foregroundStyle(Palette.warning) }
            // Canvas `MacHoja` (esperando): «Cancelar» y «Abrir otra vez», centrados.
            HStack(spacing: 8) {
                if let cancel {
                    Button("Cancelar", action: cancel)
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
                        .keyboardShortcut(.cancelAction)
                }
                if let url {
                    Button { open(url) } label: { Label("Abrir otra vez", systemImage: "arrow.up.forward.app") }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
                        .fontWeight(.semibold)
                }
            }
            .padding(.top, 8)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                if Task.isCancelled { return }
                do {
                    let state = try await BankServer.browserState(linkToken: link)
                    if case .waiting = state { problem = nil; continue }
                    onFinished(state)
                    return
                } catch is CancellationError {
                    return
                } catch BankServerError.offline {
                    // Sin internet un momento: no corta la espera.
                    problem = BankText.message(for: BankServerError.offline)
                } catch {
                    // Lo demás (el tope de bancos, 403; la ventana que ya no existe, 404; un fallo de Plaid) no se
                    // arregla esperando: antes la hoja se quedaba en «Esperando…» para siempre (revisión 3).
                    onFailed(error)
                    return
                }
            }
        }
    }

    private func open(_ url: URL) {
        #if canImport(AppKit)
        NSWorkspace.shared.open(url)
        #endif
    }
}

// MARK: - Recién conectado (canvas `Trayendo`, `Llegaron`)

private struct BankFetchingStep: View {
    let connection: BankConnection
    let onDone: () -> Void
    @Environment(\.modelContext) private var modelContext
    @State private var sync = BankFeedSync.shared
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @CompanyQuery(filter: BankTransaction.visible(#Predicate { $0.sourceRaw == "plaid" })) private var plaid: [BankTransaction]
    @CompanyQuery private var invoices: [Invoice]
    @CompanyQuery private var bills: [Bill]
    @ScaledMetric(relativeTo: .largeTitle) private var bigNumber: CGFloat = 56

    private var mine: [BankFeed] { feeds.filter { $0.connectionID == connection.id && $0.accountID != nil } }
    private var done: Bool { sync.firstFetch[connection.serverID]?.done ?? true }
    /// Lo que llegó de este banco y sigue por revisar: desde que se conectó (tras reconectar, la cuenta tiene también lo
    /// del banco de antes).
    private var arrived: [BankTransaction] {
        let ids = Set(mine.compactMap(\.accountID))
        return plaid.filter { ids.contains($0.accountID ?? UUID()) && $0.isPending && $0.importedAt >= connection.connectedAt }
    }

    var body: some View {
        let arrived = arrived
        ScrollView {
            VStack(spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    BankLogo(connection: connection, size: 64)
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(Palette.green, in: Circle())
                        .overlay(Circle().stroke(Palette.background, lineWidth: 3))
                        .offset(x: 6, y: 4)
                        .accessibilityHidden(true)
                }
                .padding(.bottom, 8)
                HStack(spacing: 5) {
                    StatusDot(color: Palette.green)
                    Text("\(connection.institutionName) conectado")
                }
                .font(.subheadline).foregroundStyle(Palette.positive)
                if done && !arrived.isEmpty {
                    VStack(spacing: 0) {
                        Text(verbatim: "\(arrived.count)").font(.system(size: bigNumber, weight: .bold)).monospacedDigit()
                        Text("movimientos llegaron a «Por revisar»").font(.title2.bold())
                    }
                    .foregroundStyle(Palette.ink)
                    .padding(.top, 6)
                    .accessibilityElement(children: .combine)
                    let suggested = suggestedCount(arrived)
                    if suggested > 0 {
                        Text("\(suggested) ya traen una sugerencia por tus reglas y tu historial. Tú confirmas.")
                            .font(.subheadline).foregroundStyle(Palette.ink2)
                    }
                } else if done {
                    Text("Aún no hay movimientos nuevos").font(.title.bold()).foregroundStyle(Palette.ink).padding(.top, 6)
                    Text("El banco no tiene nada desde las fechas que elegiste. En cuanto haya movimientos, llegan solos a «Por revisar».")
                        .font(.subheadline).foregroundStyle(Palette.ink2)
                } else {
                    Text("Trayendo tus movimientos…").font(.title.bold()).foregroundStyle(Palette.ink).padding(.top, 6)
                    Text("La primera vez tarda de unos segundos a unos minutos. No hace falta esperar aquí: te avisamos cuando lleguen.")
                        .font(.subheadline).foregroundStyle(Palette.ink2)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .accessibilityElement(children: .combine)

            if !done {
                BankIndeterminateBar(label: String(localized: "Trayendo movimientos"))
                    .padding(.horizontal, 32).padding(.top, 22)
            }

            VStack(spacing: 0) {
                ForEach(Array(mine.enumerated()), id: \.element.id) { index, feed in
                    feedRow(feed, count: arrived.filter { $0.accountID == feed.accountID }.count, first: index == 0)
                }
            }
            .bankCard()
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 22)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
        // «Te avisamos cuando lleguen»: el permiso para avisar, la primera vez.
        .onAppear { BankPush.askPermission() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if done && !arrived.isEmpty {
                BankSheetFooter(title: String(localized: "Revisar ahora"), action: onDone) {
                    BankSheetLink(title: String(localized: "Más tarde"), action: onDone)
                }
            } else {
                BankSheetFooter(title: String(localized: "Seguir en Banca"), action: onDone)
            }
        }
    }

    private func feedRow(_ feed: BankFeed, count: Int, first: Bool) -> some View {
        let account = accounts.first { $0.id == feed.accountID }
        return HStack(spacing: 12) {
            IconTile(systemImage: feed.isCreditCard ? "creditcard" : "building.columns", foreground: Palette.surface2,
                     symbol: Palette.ink)
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: account?.maskedName ?? feed.displayName).foregroundStyle(Palette.ink)
                    Text("Desde el \(feed.importFrom.formatted(.appDateTime.day().month(.abbreviated).year()))")
                        .font(.footnote).foregroundStyle(Palette.ink2)
                }
                Spacer(minLength: 8)
                if done {
                    Text(count == 0 ? String(localized: "Sin movimientos")
                         : count == 1 ? String(localized: "1 movimiento") : String(localized: "\(count) movimientos"))
                        .foregroundStyle(Palette.ink2)
                } else {
                    ProgressView().controlSize(.small).accessibilityLabel("Trayendo")
                }
            }
            .frame(minHeight: 60)
            .padding(.trailing, 16)
            .overlay(alignment: .top) { if !first { Rectangle().fill(Palette.separator).frame(height: 0.5) } }
        }
        .padding(.leading, 16)
        .accessibilityElement(children: .combine)
    }

    private func suggestedCount(_ transactions: [BankTransaction]) -> Int {
        let context = BankInboxContext(books: Bookkeeper(context: modelContext), accounts: accounts, invoices: invoices, bills: bills)
        return transactions.filter { context.suggestion(for: $0).kind != .none }.count
    }
}

// MARK: - Avisos (canvas `ConectarAviso`)

private struct BankProblemStep: View {
    let problem: BankConnectProblem
    let banksLimit: Int
    let primary: () -> Void
    let secondary: () -> Void

    var body: some View {
        let text = texts
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 6) {
                    BankSheetTile(systemImage: text.icon, foreground: Palette.ink2, background: Palette.surface2)
                    Text(text.title).font(.title2.bold()).foregroundStyle(Palette.ink).padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)
                    Text(text.body).font(.subheadline).foregroundStyle(Palette.ink2)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
                .accessibilityElement(children: .combine)
            }
            .scrollBounceBehavior(.basedOnSize)
            BankSheetFooter(title: text.primary, action: primary) {
                BankSheetLink(title: text.secondary, action: secondary)
            }
        }
        .background(Palette.background)
    }

    private var texts: (icon: String, title: String, body: String, primary: String, secondary: String) {
        switch problem {
        case .cancelled:
            ("xmark", String(localized: "No se conectó ningún banco"),
             String(localized: "La ventana de Plaid se cerró antes de terminar. No se guardó nada y tus libros siguen igual."),
             String(localized: "Intentar otra vez"), String(localized: "Ahora no"))
        case .offline:
            ("wifi.slash", String(localized: "Sin conexión a internet"),
             String(localized: "Para conectar un banco hace falta internet. Tus libros siguen funcionando sin conexión."),
             String(localized: "Reintentar"), String(localized: "Ahora no"))
        case .bankDown(let name):
            ("building.columns",
             name.map { String(localized: "\($0) no responde ahora") } ?? String(localized: "El banco no responde ahora"),
             String(localized: "A veces el banco está en mantenimiento. No se guardó nada; prueba en unos minutos o, mientras tanto, importa un archivo."),
             String(localized: "Intentar otra vez"), String(localized: "Importar CSV u OFX"))
        case .noAccounts(let name):
            ("creditcard", String(localized: "Este banco no trajo cuentas que sirvan"),
             String(localized: "Chirogra lee cuentas de cheques, de ahorro y tarjetas de crédito. \(name) no compartió ninguna de esas."),
             String(localized: "Elegir otras cuentas"), String(localized: "Cerrar"))
        case .limit:
            ("link", String(localized: "Ya tienes \(banksLimit) bancos conectados"),
             banksLimit >= 25
                ? String(localized: "Es el tope de Chirogra para contadores. Desconecta uno que ya no uses para conectar otro.")
                : String(localized: "Es el tope de Chirogra + Bank. Desconecta uno que ya no uses, o pasa a Chirogra para contadores, que llega a 25."),
             String(localized: "Gestionar bancos"), String(localized: "Ver planes"))
        case .server:
            ("icloud", String(localized: "No se pudo conectar el banco"),
             String(localized: "Falló algo en el servidor de Chirogra; no es tu internet ni tu banco. No se guardó nada. Prueba otra vez en unos minutos."),
             String(localized: "Intentar otra vez"), String(localized: "Importar CSV u OFX"))
        case .connectionsLimit:
            ("clock", String(localized: "Espera unos días para conectar otro banco"),
             BankText.message(for: BankServerError.connectionsLimit),
             String(localized: "Entendido"), String(localized: "Importar CSV u OFX"))
        case .trialLimit:
            ("clock", String(localized: "Tope de la prueba gratis"),
             BankText.message(for: BankServerError.trialLimit),
             String(localized: "Entendido"), String(localized: "Importar CSV u OFX"))
        case .alreadyConnected(let connection):
            ("link", String(localized: "\(connection.institutionName) ya está conectado"),
             connection.status == .needsLogin
                ? String(localized: "Ese banco pide que vuelvas a entrar. Entra otra vez en el que ya tienes: se pone al día solo, sin repetir movimientos ni pagar dos conexiones.")
                : String(localized: "Ya trae sus movimientos a tus libros. Conectarlo otra vez los repetiría. Si quieres, vuelve a entrar en el que ya tienes."),
             String(localized: "Volver a entrar"), String(localized: "Ahora no"))
        case .other(let message):
            ("exclamationmark.triangle", String(localized: "No se pudo conectar"), message,
             String(localized: "Intentar otra vez"), String(localized: "Ahora no"))
        }
    }
}

// MARK: - Hoja de planes (canvas `Planes`)

/// Los tres planes, con una línea de qué trae cada uno, para elegir y comprar con StoreKit. Desde «Conectar banco»
/// propone Chirogra + Bank.
struct BankPlansView: View {
    enum Origin {
        case connect, settings
        /// Quien aún no tiene plan (canvas, página 5.2): al terminar los 7 días de uso libre o con la suscripción vencida.
        /// La abre la raíz en lugar de la pantalla de la tienda.
        case firstPlan
    }
    let origin: Origin
    /// Ya tiene un plan con banco (o acaba de comprarlo).
    var onBankPlan: () -> Void = {}
    @Environment(\.purchase) private var purchase
    @Environment(\.dismiss) private var dismiss
    @State private var store = SubscriptionStore.shared
    @State private var selected: SubscriptionStore.Plan = .bank
    @State private var buying = false
    @State private var errorMessage: String?
    @State private var redeeming = false

    /// Sin plan: con la prueba gratis aún sin usar, o con la suscripción vencida.
    private enum Moment { case change, trial, lapsed }

    private var moment: Moment {
        guard origin == .firstPlan else { return .change }
        return store.canStartTrial ? .trial : .lapsed
    }

    private struct Option {
        let plan: SubscriptionStore.Plan
        let name: String
        let fallbackPrice: String
        let line: String
    }

    private var options: [Option] {
        [Option(plan: .standard, name: "Chirogra", fallbackPrice: "$29.99",
                line: String(localized: "Tus libros completos. El banco entra importando un archivo.")),
         Option(plan: .bank, name: "Chirogra + Bank", fallbackPrice: "$34.99",
                line: String(localized: "Todo lo de Chirogra, y los movimientos de tu banco llegan solos.")),
         Option(plan: .accountant, name: String(localized: "Chirogra para contadores"), fallbackPrice: "$99.99",
                line: String(localized: "Para quien lleva los libros de sus clientes. Ya incluye el banco conectado."))]
    }

    /// El plan vigente (`nil` sin suscripción).
    private var current: SubscriptionStore.Plan? {
        if case .subscribed = store.status { return store.plan }
        return nil
    }

    private func product(_ plan: SubscriptionStore.Plan) -> Product? {
        switch plan {
        case .standard: store.product
        case .bank: store.bankProduct
        case .accountant: store.accountantProduct
        }
    }

    private func price(_ option: Option) -> String { product(option.plan)?.displayPrice ?? option.fallbackPrice }

    /// El plan trae la prueba gratis (si la App Store aún no respondió, se supone que sí: los tres la tienen).
    private func hasTrial(_ plan: SubscriptionStore.Plan) -> Bool {
        guard let product = product(plan) else { return true }
        return product.subscription?.introductoryOffer?.paymentMode == .freeTrial
    }

    /// Cuándo se cobraría por primera vez si la prueba empieza hoy.
    private func trialEnd(_ plan: SubscriptionStore.Plan) -> Date {
        let calendar = Calendar.current
        if let period = product(plan)?.subscription?.introductoryOffer?.period {
            let component: Calendar.Component = switch period.unit {
            case .day: .day
            case .week: .weekOfYear
            case .month: .month
            case .year: .year
            @unknown default: .day
            }
            if let date = calendar.date(byAdding: component, value: period.value, to: .now) { return date }
        }
        return calendar.date(byAdding: .day, value: 14, to: .now) ?? .now
    }

    private func ctaTitle(_ chosen: Option, same: Bool) -> String {
        switch moment {
        case .trial: hasTrial(chosen.plan) ? String(localized: "Empezar 14 días gratis") : String(localized: "Suscribirme a \(chosen.name)")
        case .lapsed: String(localized: "Suscribirme a \(chosen.name)")
        case .change: same ? String(localized: "Este es tu plan") : String(localized: "Continuar con \(chosen.name)")
        }
    }

    private func note(_ chosen: Option) -> String {
        let price = price(chosen)
        switch moment {
        case .trial where hasTrial(chosen.plan):
            let from = trialEnd(chosen.plan).dayMonth
            return String(localized: "Hoy no se cobra nada. Desde el \(from), \(price) al mes por \(chosen.name); se renueva sola. Cancela antes, cuando quieras, en los ajustes de tu Apple ID.")
        case .trial, .lapsed:
            return String(localized: "\(price) al mes desde hoy. Se renueva sola; cancela cuando quieras en los ajustes de tu Apple ID.")
        case .change:
            return String(localized: "\(price) al mes. Se renueva sola; cancela cuando quieras en los ajustes de tu Apple ID.")
        }
    }

    var body: some View {
        let chosen = options.first { $0.plan == selected } ?? options[1]
        let same = moment == .change && selected == current
        #if os(macOS)
        macBody(chosen, same: same)
        #else
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(heading).font(.title.bold()).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    Text(lead).font(.subheadline).foregroundStyle(Palette.ink2)
                }
                .padding(.horizontal, 24)
                VStack(spacing: 10) {
                    ForEach(options, id: \.name) { option in planCard(option) }
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 18)
            }
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                BankSheetFooter(title: ctaTitle(chosen, same: same), working: buying, disabled: same,
                                action: { Task { await buy() } }) {
                    if moment == .lapsed {
                        BankSheetLink(title: String(localized: "Seguir en solo lectura")) { dismiss() }
                    }
                }
                Text(verbatim: note(chosen))
                    .font(.footnote).foregroundStyle(Palette.ink2).multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .fixedSize(horizontal: false, vertical: true)
                // Lo que pide Apple en la hoja de compra: restaurar, canjear un código, términos y privacidad.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 22) { storeLinks }
                    VStack(spacing: 0) {
                        HStack(spacing: 22) {
                            Button("Restaurar compras") { Task { await restore() } }
                            if origin == .firstPlan { Button("Canjear código") { redeeming = true } }
                        }
                        HStack(spacing: 22) {
                            Link("Términos", destination: ChirograLinks.termsOfUse)
                            if let privacy = ChirograLinks.privacyPolicy { Link("Privacidad", destination: privacy) }
                        }
                    }
                }
                .font(.footnote)
                .buttonStyle(.plain)
                .foregroundStyle(Palette.brand)
                .frame(minHeight: Metrics.target)
                .padding(.horizontal, Metrics.gutter)
            }
            .background(Palette.background)
        }
        .modifier(PlansBehavior(view: self))
        #endif
    }

    /// Lo que va igual en las dos formas: el aviso de error, canjear un código y el plan elegido al abrir.
    private struct PlansBehavior: ViewModifier {
        let view: BankPlansView
        func body(content: Content) -> some View {
            content
                .failureAlert(view.$errorMessage)
                .offerCodeRedemption(isPresented: view.$redeeming) { _ in
                    Task {
                        await view.store.refresh()
                        if view.origin == .firstPlan, !view.store.isReadOnly { view.dismiss() }
                    }
                }
                .onAppear {
                    if let current = view.current, view.origin == .settings { view.selected = current }
                    if view.origin == .firstPlan { view.selected = .standard }
                }
        }
    }

    #if os(macOS)
    /// Mac (canvas `MacHoja`, planes): el título, los tres planes en fila y abajo la nota con los botones.
    private func macBody(_ chosen: Option, same: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(heading).font(.title3.bold()).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    Text(lead).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .top, spacing: 12) {
                    ForEach(options, id: \.name) { option in macPlanCard(option) }
                }
                .fixedSize(horizontal: false, vertical: true)
                // Lo que pide Apple en la hoja de compra: canjear un código, términos y privacidad.
                HStack(spacing: 18) {
                    if origin == .firstPlan { Button("Canjear código") { redeeming = true } }
                    Link("Términos", destination: ChirograLinks.termsOfUse)
                    if let privacy = ChirograLinks.privacyPolicy { Link("Privacidad", destination: privacy) }
                }
                .font(.footnote)
                .buttonStyle(.plain)
                .foregroundStyle(Palette.brand)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            BankSheetFooter(note: note(chosen), title: ctaTitle(chosen, same: same), working: buying, disabled: same,
                            action: { Task { await buy() } }) {
                BankSheetLink(title: String(localized: "Restaurar compras")) { Task { await restore() } }
                if moment == .lapsed {
                    BankSheetLink(title: String(localized: "Seguir en solo lectura")) { dismiss() }
                }
            }
        }
        .modifier(PlansBehavior(view: self))
    }

    private func macPlanCard(_ option: Option) -> some View {
        let isOn = option.plan == selected
        return Button {
            selected = option.plan
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Circle()
                        .strokeBorder(isOn ? Palette.brandFill : Palette.chevron, lineWidth: isOn ? 4.5 : 1)
                        .background(Circle().fill(Palette.surface))
                        .frame(width: 14, height: 14)
                        .accessibilityHidden(true)
                    Text(verbatim: option.name).fontWeight(.semibold).foregroundStyle(Palette.ink)
                }
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(verbatim: price(option)).font(.title2.bold()).foregroundStyle(Palette.ink)
                    Text(" al mes").font(.caption).foregroundStyle(Palette.ink2)
                }
                .padding(.top, 4)
                Text(verbatim: option.line).font(.callout).foregroundStyle(Palette.ink2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if moment == .trial, hasTrial(option.plan) {
                    HStack(spacing: 5) { StatusDot(color: Palette.green); Text("14 días gratis") }
                        .font(.caption).foregroundStyle(Palette.positive).padding(.top, 2)
                } else if moment == .change, option.plan == current {
                    HStack(spacing: 5) { StatusDot(color: Palette.green); Text("Tu plan actual") }
                        .font(.caption).foregroundStyle(Palette.positive).padding(.top, 2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isOn ? Palette.brand : Palette.separator, lineWidth: isOn ? 2 : 0.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
    #endif

    @ViewBuilder private var storeLinks: some View {
        Button("Restaurar compras") { Task { await restore() } }
        if origin == .firstPlan { Button("Canjear código") { redeeming = true } }
        Link("Términos", destination: ChirograLinks.termsOfUse)
        if let privacy = ChirograLinks.privacyPolicy { Link("Privacidad", destination: privacy) }
    }

    private var heading: String {
        switch moment {
        case .trial:
            store.isInFreeUse ? String(localized: "Elige tu plan")
                : String(localized: "Tus \(SubscriptionStore.freeUseDays) días de uso libre terminaron")
        case .lapsed: String(localized: "Tu suscripción venció")
        case .change:
            origin == .connect ? String(localized: "El banco conectado va con Chirogra + Bank") : String(localized: "Elige tu plan")
        }
    }

    private var lead: String {
        switch moment {
        case .trial:
            return String(localized: "Elige un plan para seguir. Los primeros 14 días son gratis: hoy no se cobra nada.")
        case .lapsed:
            return String(localized: "Tus libros están en solo lectura: puedes verlos y exportarlos, pero no registrar nada nuevo. Elige un plan para seguir.")
        case .change:
            break
        }
        return switch (origin, current) {
        case (.connect, .standard?):
            String(localized: "Hoy tienes Chirogra. Cambia de plan para que tus movimientos lleguen solos; todo lo demás sigue igual.")
        case (.connect, _):
            String(localized: "Para que los movimientos de tu banco lleguen solos, elige un plan con banco. Tus libros no cambian con el plan.")
        case (.settings, .bank?):
            String(localized: "Tienes Chirogra + Bank: el banco conectado está incluido. Puedes cambiar cuando quieras.")
        case (.settings, _), (.firstPlan, _):
            String(localized: "Puedes cambiar cuando quieras. Tus libros no cambian con el plan.")
        }
    }

    private func planCard(_ option: Option) -> some View {
        let isOn = option.plan == selected
        return Button {
            selected = option.plan
        } label: {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle().strokeBorder(Palette.chevron, lineWidth: 1.5).opacity(isOn ? 0 : 1)
                    if isOn {
                        Circle().fill(Palette.brandFill)
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .frame(width: 22, height: 22)
                .padding(.top, 1)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(verbatim: option.name).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                        Spacer(minLength: 0)
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(verbatim: price(option)).foregroundStyle(Palette.ink)
                            Text(" al mes").font(.footnote).foregroundStyle(Palette.ink2)
                        }
                        .fixedSize()
                    }
                    Text(verbatim: option.line).font(.subheadline).foregroundStyle(Palette.ink2)
                        .multilineTextAlignment(.leading)
                    if moment == .trial, hasTrial(option.plan) {
                        HStack(spacing: 5) { StatusDot(color: Palette.green); Text("14 días gratis") }
                            .font(.footnote).foregroundStyle(Palette.positive).padding(.top, 2)
                    } else if moment == .change, option.plan == current {
                        HStack(spacing: 5) { StatusDot(color: Palette.green); Text("Tu plan actual") }
                            .font(.footnote).foregroundStyle(Palette.positive).padding(.top, 2)
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                    .strokeBorder(Palette.brand, lineWidth: 2).opacity(isOn ? 1 : 0)
            }
            .contentShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func buy() async {
        guard let product = product(selected) else {
            errorMessage = String(localized: "La App Store no responde ahora. Inténtalo en un momento.")
            return
        }
        buying = true
        defer { buying = false }
        do {
            if case .success(let verification) = try await purchase(product), case .verified(let transaction) = verification {
                await transaction.finish()
            }
            await store.refresh()
            if origin == .firstPlan {
                if !store.isReadOnly { dismiss() }
            } else if store.includesBank { onBankPlan() } else if origin == .settings, current == selected { dismiss() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restore() async {
        try? await AppStore.sync()
        await store.refresh()
        if origin == .firstPlan, !store.isReadOnly { dismiss() }
        if store.includesBank, origin == .connect { onBankPlan() }
    }
}

/// La hoja de planes fuera de «Conectar banco» (Banca, Bancos conectados, la cuenta): en el iPhone y el iPad con la «X»
/// arriba; en el Mac (canvas `MacHoja`, planes), a 760 de ancho, con «Cancelar» en la fila de botones y Esc.
struct BankPlansSheet: View {
    let origin: BankPlansView.Origin
    var onBankPlan: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BankPlansView(origin: origin, onBankPlan: onBankPlan)
                #if os(macOS)
                .safeAreaPadding(.top, 20)
                .environment(\.bankSheetCancel, { dismiss() })
                .onExitCommand { dismiss() }
                #else
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar", systemImage: "xmark") { dismiss() }.headerButton()
                    }
                }
                #endif
        }
        #if os(macOS)
        .frame(minWidth: 760, idealWidth: 760, minHeight: 380, idealHeight: 380)
        #endif
    }
}
