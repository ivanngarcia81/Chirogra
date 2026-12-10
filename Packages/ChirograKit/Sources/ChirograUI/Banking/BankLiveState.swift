import ChirograCore
import ChirograData
import SwiftData
import SwiftUI

// MARK: - Cómo está cada banco conectado (canvas «Chirogra — 1.5», página 2)
//
// Sin cápsulas: un punto de color y una palabra («● Al día · hace 5 min»). Lo usan las filas de Banca, «Bancos
// conectados», el aviso de arriba de Banca y Más.

enum BankLiveState: Equatable {
    case upToDate(Date?)
    case updating
    case fetchingHistory
    case needsLogin
    /// Sin plan con banco: lo traído se queda, lo nuevo no llega. Con la fecha de la última vez que llegó algo.
    case paused(Date?)
    case offline(Date?)
    case problem(String)

    /// «Al día», «Pide volver a entrar»…
    var word: String {
        switch self {
        case .upToDate: String(localized: "Al día")
        case .updating: String(localized: "Actualizando…")
        case .fetchingHistory: String(localized: "Trayendo el historial…")
        case .needsLogin: String(localized: "Pide volver a entrar")
        case .paused: String(localized: "En pausa")
        case .offline: String(localized: "Sin conexión")
        case .problem(let message): message
        }
    }

    /// « · hace 5 min», « · hasta el 30 nov» o nada.
    var when: String {
        switch self {
        case .upToDate(let date?), .offline(let date?):
            " · " + Self.relative(date)
        case .paused(let date?):
            " · " + String(localized: "hasta el \(date.dayMonth)")
        default: ""
        }
    }

    /// «ahora» en el primer minuto (no «hace 1 s»); después «hace 5 min», «hace 2 h»…
    static func relative(_ date: Date) -> String {
        Date().timeIntervalSince(date) < 60 ? String(localized: "ahora")
            : date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated))
    }

    var dot: Color {
        switch self {
        case .upToDate: Palette.green
        case .updating, .fetchingHistory: Palette.blue
        case .needsLogin, .problem: Palette.orange
        case .paused, .offline: Palette.gray
        }
    }

    var textColor: Color {
        switch self {
        case .upToDate: Palette.positive
        case .updating, .fetchingHistory: Palette.info
        case .needsLogin, .problem: Palette.warning
        case .paused, .offline: Palette.ink2
        }
    }
}

extension BankFeedSync {
    /// Cómo está un banco ahora, para enseñarlo. Sin plan con banco los bancos quedan en pausa (las pruebas de la app
    /// Debug no lo necesitan). De uno que este aparato no trae (sin sesión, o de otra cuenta), lo que dejó el aparato que
    /// sí lo trae, que llega por iCloud.
    func liveState(of connection: BankConnection) -> BankLiveState {
        let id = connection.serverID
        guard access(to: connection) == .full else {
            if connection.status == .needsLogin { return .needsLogin }
            if connection.history == .fetching { return .fetchingHistory }
            return .upToDate(connection.lastSyncAt)
        }
        if connection.status == .needsLogin || problems[id] == .needsLogin { return .needsLogin }
        let store = SubscriptionStore.shared
        var checksPlan = BankServer.testSecret == nil
        #if DEBUG
        // `-qa.bancoPlanVence <días>`: también con los bancos de prueba, para ver «En pausa» y «se desconectan el…».
        if UserDefaults.standard.object(forKey: "qa.bancoPlanVence") != nil { checksPlan = true }
        #endif
        if checksPlan, !store.includesBank, store.status != .notConfigured, store.status != .unknown {
            return .paused(connection.lastSyncAt)
        }
        if isFetchingHistory(connection) { return .fetchingHistory }
        if syncing.contains(id) { return .updating }
        switch problems[id] {
        case .offline?: return .offline(connection.lastSyncAt)
        case .noPlan?: return .paused(connection.lastSyncAt)
        case nil, .busy?: break
        case let problem?: return .problem(BankText.message(for: problem))
        }
        if connection.history == .fetching { return .fetchingHistory }
        return .upToDate(connection.lastSyncAt)
    }
}

/// «● Al día · hace 5 min» (canvas `.st`): el punto, la palabra en su color y el cuándo en gris. En la fila elegida de
/// la columna maestro, todo en blanco.
struct BankStateLine: View {
    let state: BankLiveState
    /// El banco a la derecha, en gris (filas de Banca).
    var bankName: String? = nil
    /// En lugar del cuándo: « · de otra cuenta de Chirogra» (canvas `BancosSocio`).
    var detail: String? = nil
    @Environment(\.isMasterRowSelected) private var isSelected

    var body: some View {
        let colors = MasterRowColors(isSelected: isSelected)
        HStack(spacing: 5) {
            StatusDot(color: isSelected ? Palette.onBrandFill : state.dot)
            HStack(spacing: 0) {
                Text(verbatim: state.word).foregroundStyle(isSelected ? colors.secondary : state.textColor).lineLimit(1).layoutPriority(1)
                Text(verbatim: detail ?? state.when).foregroundStyle(colors.secondary).lineLimit(1)
            }
            // El estado antes que el nombre del banco (si no caben, se corta el banco).
            .layoutPriority(1)
            if let bankName {
                Spacer(minLength: 6)
                Text(verbatim: bankName).foregroundStyle(colors.secondary).lineLimit(1)
            }
        }
        .font(MasterRowColors.detailFont)
        .accessibilityElement(children: .combine)
    }
}

/// Fila de la columna maestro de Banca (iPad y Mac) para una cuenta con banco conectado: nombre y saldo arriba, el
/// estado del banco debajo.
struct BankMasterRow: View {
    let title: String
    let amount: String
    let state: BankLiveState
    let bankName: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isMasterRowSelected) private var isSelected

    var body: some View {
        let colors = MasterRowColors(isSelected: isSelected)
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).lineLimit(2)
                Spacer(minLength: 8)
                Text(amount).monospacedDigit().foregroundStyle(colors.amount(Palette.ink)).fixedSize()
            }
            BankStateLine(state: state, bankName: dynamicTypeSize.isAccessibilitySize ? nil : bankName)
        }
        .font(.body)
        .foregroundStyle(colors.primary)
        #if os(macOS)
        .padding(.vertical, 3)
        #else
        .padding(.vertical, 6)
        #endif
        .accessibilityElement(children: .combine)
    }
}

// MARK: - El aviso de arriba de Banca (canvas `Main`: trayendo, pide volver a entrar, sin plan, sin conexión)

/// Lo que hay que saber de los bancos, uno a la vez: pide volver a entrar (sin eso dejan de llegar movimientos), el
/// historial que está llegando, sin plan con banco o sin internet.
struct BankBanner: Equatable {
    enum Kind: Equatable {
        /// Este aparato no tiene sesión: los bancos se ven, pero no se tocan (canvas `BancaSinSesion`).
        case noSession
        case needsLogin(BankConnection)
        case fetching(BankConnection)
        /// El banco tiene una cuenta que aún no se compartió (canvas `BancaCuentaNueva`).
        case newAccount(BankConnection)
        case paused
        /// Sin plan con banco, con la fecha en que se desconectan (canvas `BancaSinPlan30`).
        case planEnding(Date)
        /// Se desconectaron por pasar 30 días sin plan con banco (canvas `BancaDesconectados`).
        case planDisconnected(Date?)
        /// Tras bajar a un plan con menos bancos, los de más se desconectan en esa fecha (revisión externa del 10-dic).
        case overLimit(BankServer.OverLimit)
        case offline
    }

    let kind: Kind

    /// El aviso que toca con estos bancos (`nil` si todo va bien).
    @MainActor
    static func current(_ connections: [BankConnection], disconnected: [BankConnection] = [], sync: BankFeedSync) -> BankBanner? {
        // Sin ningún banco activo, los que el servidor desconectó por falta de plan.
        if connections.isEmpty, let gone = disconnected.first(where: { sync.isPlanDisconnected($0) }) {
            return BankBanner(kind: .planDisconnected(sync.planDisconnectionDate(of: gone)))
        }
        let access = connections.map { sync.access(to: $0) }
        if !sync.noSessionNoticeHidden, access.contains(.noSession) { return BankBanner(kind: .noSession) }
        // Los de otra cuenta no avisan aquí: desde este aparato no se puede hacer nada con ellos.
        let reachable = zip(connections, access).filter { $0.1 != .otherAccount }.map(\.0)
        if let connection = reachable.first(where: { sync.liveState(of: $0) == .needsLogin }) {
            return BankBanner(kind: .needsLogin(connection))
        }
        if !connections.isEmpty, let over = sync.overLimit, !over.connections.isEmpty {
            return BankBanner(kind: .overLimit(over))
        }
        let states = connections.filter { sync.access(to: $0) == .full }.map { ($0, sync.liveState(of: $0)) }
        if let (connection, _) = states.first(where: { $0.1 == .fetchingHistory }) { return BankBanner(kind: .fetching(connection)) }
        if let connection = connections.first(where: { sync.hasNewAccounts($0) && !sync.hiddenNewAccounts.contains($0.serverID) }) {
            return BankBanner(kind: .newAccount(connection))
        }
        if states.contains(where: { if case .paused = $0.1 { true } else { false } }) {
            if let date = sync.disconnectDate { return BankBanner(kind: .planEnding(date)) }
            return BankBanner(kind: .paused)
        }
        if states.contains(where: { if case .offline = $0.1 { true } else { false } }) { return BankBanner(kind: .offline) }
        return nil
    }
}

struct BankBannerCard: View {
    let banner: BankBanner
    let reconnect: (BankConnection) -> Void
    let showPlans: () -> Void
    let retry: () -> Void
    @State private var signingIn = false
    @State private var choosingAccounts: BankConnection?

    var body: some View {
        let texts = texts
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                leading
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        StatusDot(color: texts.dot)
                        Text(verbatim: texts.kicker).foregroundStyle(texts.color)
                    }
                    .font(.footnote)
                    Text(verbatim: texts.title).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                    Text(verbatim: texts.body).font(.subheadline).foregroundStyle(Palette.ink2)
                }
                .accessibilityElement(children: .combine)
            }
            if case .fetching = banner.kind {
                BankIndeterminateBar(label: String(localized: "Trayendo el historial"))
            }
            if let action = texts.action {
                if let later = texts.later {
                    // El botón y «Ahora no» en una línea si caben (canvas: `flex-wrap`); si no, uno debajo del otro.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) {
                            Button(action.title, action: action.run).buttonStyle(.primary).frame(minWidth: 230)
                            BankSheetLink(title: String(localized: "Ahora no"), action: later).fixedSize()
                        }
                        VStack(spacing: 0) {
                            Button(action.title, action: action.run).buttonStyle(.primary)
                            BankSheetLink(title: String(localized: "Ahora no"), action: later).frame(maxWidth: .infinity)
                        }
                    }
                } else {
                    Button(action.title, action: action.run).buttonStyle(.primary)
                }
            }
        }
        .padding(16)
        .sheet(isPresented: $signingIn) { BankConnectFlow(signInOnly: true) }
        .sheet(item: $choosingAccounts) { BankConnectFlow(newAccountsFor: $0) }
    }

    @ViewBuilder private var leading: some View {
        switch banner.kind {
        case .needsLogin(let connection), .fetching(let connection), .newAccount(let connection):
            BankLogo(connection: connection, size: 36)
        case .noSession:
            IconTile(systemImage: "person.fill", foreground: Palette.gray)
        case .planDisconnected:
            IconTile(systemImage: "powerplug", foreground: Palette.gray)
        case .overLimit:
            IconTile(systemImage: "calendar.badge.clock", foreground: Palette.gray)
        case .paused, .planEnding:
            IconTile(systemImage: "pause", foreground: Palette.gray)
        case .offline:
            IconTile(systemImage: "wifi.slash", foreground: Palette.gray)
        }
    }

    private struct Action {
        let title: String
        let run: () -> Void
    }

    private struct Texts {
        let dot: Color
        let color: Color
        let kicker: String
        let title: String
        let body: String
        var action: Action?
        /// «Ahora no»: quita el aviso en este aparato.
        var later: (() -> Void)? = nil

        init(_ state: BankLiveState, _ kicker: String, _ title: String, _ body: String, action: Action? = nil) {
            (dot, color, self.kicker, self.title, self.body, self.action) = (state.dot, state.textColor, kicker, title, body, action)
        }

        init(dot: Color, color: Color, _ kicker: String, _ title: String, _ body: String, action: Action? = nil) {
            (self.dot, self.color, self.kicker, self.title, self.body, self.action) = (dot, color, kicker, title, body, action)
        }
    }

    private var texts: Texts {
        switch banner.kind {
        case .noSession:
            let device = ChirograAccount.deviceKind
            var texts = Texts(.paused(nil), String(localized: "Sin sesión en este \(device)"),
                              String(localized: "Aquí solo ves tus bancos"),
                              String(localized: "Tus movimientos llegan igual, por iCloud. Para actualizar, volver a entrar o cambiar adónde va cada cuenta desde este \(device), inicia sesión."),
                              action: Action(title: String(localized: "Iniciar sesión en este \(device)")) { signingIn = true })
            texts.later = { withAnimation { BankFeedSync.shared.noSessionNoticeHidden = true } }
            return texts
        case .fetching(let connection):
            return Texts(.fetchingHistory, String(localized: "Trayendo el historial"),
                         String(localized: "\(connection.institutionName), recién conectado"),
                         String(localized: "La primera vez tarda de unos segundos a unos minutos. Puedes seguir trabajando: los movimientos van llegando a «Por revisar»."))
        case .needsLogin(let connection):
            return Texts(.needsLogin, String(localized: "Pide volver a entrar"),
                         String(localized: "\(connection.institutionName) dejó de enviar movimientos"),
                         connection.lastSyncAt.map {
                             String(localized: "Pasa cuando cambias la contraseña, o cada cierto tiempo porque el banco lo pide. Desde el \($0.dayMonth) no llega nada nuevo; lo que ya tienes no se toca.")
                         } ?? String(localized: "Pasa cuando cambias la contraseña, o cada cierto tiempo porque el banco lo pide. Lo que ya tienes no se toca."),
                         action: Action(title: String(localized: "Volver a entrar")) { reconnect(connection) })
        case .newAccount(let connection):
            var texts = Texts(dot: Palette.blue, color: Palette.info, String(localized: "Cuenta nueva"),
                              String(localized: "\(connection.institutionName) tiene una cuenta nueva"),
                              String(localized: "Todavía no entra en tus libros. Elige si la traes y adónde va."),
                              action: Action(title: String(localized: "Elegir cuentas")) { choosingAccounts = connection })
            texts.later = { withAnimation { _ = BankFeedSync.shared.hiddenNewAccounts.insert(connection.serverID) } }
            return texts
        case .planEnding(let date):
            let days = max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now),
                                                              to: Calendar.current.startOfDay(for: date)).day ?? 0)
            let since = Calendar.current.date(byAdding: .day, value: -BankFeedSync.daysWithoutPlan, to: date)?.dayMonth ?? ""
            return Texts(dot: Palette.orange, color: Palette.warning,
                         days == 1 ? String(localized: "En pausa · falta 1 día") : String(localized: "En pausa · faltan \(days) días"),
                         String(localized: "Tus bancos se desconectan el \(date.dayMonth)"),
                         String(localized: "Lo que ya llegó se queda en tus libros. Están en pausa desde el \(since); si vuelves a un plan con banco antes del \(date.dayMonth), siguen conectados y se ponen al día solos."),
                         action: Action(title: String(localized: "Ver planes"), run: showPlans))
        case .planDisconnected(let date):
            return Texts(dot: Palette.gray, color: Palette.ink2, String(localized: "Bancos desconectados"),
                         date.map { String(localized: "Tus bancos se desconectaron el \($0.dayMonth)") }
                            ?? String(localized: "Tus bancos se desconectaron"),
                         String(localized: "Pasaron 30 días sin plan con banco. Lo que ya llegó sigue en tus libros. Para que vuelvan a llegar movimientos, elige un plan con banco y conéctalos otra vez; o sigue importando CSV u OFX."),
                         action: Action(title: String(localized: "Ver planes"), run: showPlans))
        case .overLimit(let over):
            let extra = over.connections.count
            return Texts(dot: Palette.orange, color: Palette.warning, String(localized: "Tu plan admite \(over.cap) bancos"),
                         extra == 1 ? String(localized: "1 banco se desconecta el \(over.date.dayMonth)")
                             : String(localized: "\(extra) bancos se desconectan el \(over.date.dayMonth)"),
                         String(localized: "Desde que cambiaste de plan tienes más bancos de los que admite. Ese día se desconectan los conectados más recientemente; si antes desconectas tú los que no uses (en «Gestionar bancos»), los demás siguen. Lo que ya llegó se queda en tus libros."),
                         action: Action(title: String(localized: "Ver planes"), run: showPlans))
        case .paused:
            return Texts(.paused(nil), String(localized: "Sin plan con banco"), String(localized: "Tus bancos están en pausa"),
                         String(localized: "Tu plan con banco terminó. Lo que ya llegó se queda en tus libros; lo nuevo no llega. Puedes seguir importando CSV u OFX."),
                         action: Action(title: String(localized: "Ver planes"), run: showPlans))
        case .offline:
            return Texts(.offline(nil), String(localized: "Sin conexión a internet"), String(localized: "Ves lo último que llegó"),
                         String(localized: "Tus libros funcionan sin conexión. Los bancos se actualizan solos cuando vuelva internet."),
                         action: Action(title: String(localized: "Reintentar"), run: retry))
        }
    }
}

// MARK: - Un banco que este aparato no puede tocar (canvas, página 5.1)

/// La tarjeta gris de «Bancos conectados» y del detalle de un banco cuando este aparato no tiene sesión («Iniciar sesión
/// en este iPhone») o el banco lo conectó otra cuenta de Chirogra (sin botón: solo esa cuenta puede tocarlo).
struct BankAccessCard: View {
    enum Kind {
        /// En «Bancos conectados», sin sesión.
        case noSessionBanks
        /// En el detalle de un banco, sin sesión.
        case noSessionBank
        /// En el detalle de un banco que conectó otra persona.
        case otherAccount
    }

    let kind: Kind
    @State private var signingIn = false

    var body: some View {
        let device = ChirograAccount.deviceKind
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                IconTile(systemImage: kind == .otherAccount ? "person.2.fill" : "person.fill", foreground: Palette.gray)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        StatusDot(color: Palette.gray)
                        Text(verbatim: kind == .otherAccount ? String(localized: "De otra cuenta de Chirogra")
                             : String(localized: "Sin sesión en este \(device)"))
                            .foregroundStyle(Palette.ink2)
                    }
                    .font(.footnote)
                    Text(verbatim: title).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                    Text(verbatim: message(device)).font(.subheadline).foregroundStyle(Palette.ink2)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
            }
            if kind != .otherAccount {
                Button(String(localized: "Iniciar sesión en este \(device)")) { signingIn = true }.buttonStyle(.primary)
            }
        }
        .padding(16)
        .sheet(isPresented: $signingIn) { BankConnectFlow(signInOnly: true) }
    }

    private var title: String {
        switch kind {
        case .noSessionBanks: String(localized: "Aquí solo ves tus bancos")
        case .noSessionBank: String(localized: "Aquí puedes ver este banco")
        case .otherAccount: String(localized: "Este banco lo conectó otra persona")
        }
    }

    private func message(_ device: String) -> String {
        switch kind {
        case .noSessionBanks:
            String(localized: "Tus movimientos llegan igual, por iCloud. Para actualizar, volver a entrar o cambiar adónde va cada cuenta desde este \(device), inicia sesión.")
        case .noSessionBank:
            String(localized: "Sus movimientos llegan por iCloud. Para actualizarlo, volver a entrar o cambiar adónde va cada cuenta desde este \(device), inicia sesión.")
        case .otherAccount:
            String(localized: "Lo conectó con su Apple ID. Sus movimientos llegan a estos libros, pero solo esa cuenta puede actualizarlo, cambiar adónde va o desconectarlo.")
        }
    }
}

// MARK: - «Pon el saldo de tu banco» (canvas 1.5, `PasosBanco`)

/// Las tres formas de poner el saldo del banco desde «Primeros pasos»: conectarlo (con Chirogra + Bank), importar un
/// archivo (con cualquier plan) o escribirlo a mano. Conviven: se puede cambiar de idea después.
struct BankBalanceWaysView: View {
    enum Way { case connect, importFile, manual }
    let choose: (Way) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Pon el saldo de tu banco").font(.title2.bold()).foregroundStyle(Palette.ink)
                            .accessibilityAddTraits(.isHeader)
                        Text("Elige cómo. Puedes cambiar de idea después: las tres formas conviven.")
                            .font(.subheadline).foregroundStyle(Palette.ink2)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 4, trailing: 8))
                }
                Section {
                    way(.connect, "link", color: Palette.brandFill, title: String(localized: "Conectar mi banco"),
                        detail: String(localized: "El saldo y los movimientos llegan solos · con Chirogra + Bank"), bold: true)
                    way(.importFile, "square.and.arrow.down", color: Palette.gray, title: String(localized: "Importar CSV u OFX"),
                        detail: String(localized: "El archivo que bajas de la web de tu banco · con cualquier plan"))
                    way(.manual, "pencil", color: Palette.gray, title: String(localized: "Escribir el saldo a mano"),
                        detail: String(localized: "Solo lo que hay hoy en la cuenta; los movimientos, después"))
                } footer: {
                    Text("Conectar es solo lectura: Chirogra ve tus movimientos, no mueve dinero.")
                }
            }
            .groupedList()
            .contentMargins(.top, 0, for: .scrollContent)
            #if os(iOS)
            .listSectionSpacing(.compact)
            #endif
            .screenBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar", systemImage: "xmark") { dismiss() }.headerButton()
                }
            }
            .inlineTitle()
        }
        #if os(iOS)
        // Dos tercios de la pantalla, como en el canvas (la hoja empieza bajo «Primeros pasos»).
        .presentationDetents([.fraction(0.7), .large])
        #else
        .frame(minWidth: 460, idealWidth: 500, minHeight: 420, idealHeight: 440)
        #endif
    }

    private func way(_ way: Way, _ systemImage: String, color: Color, title: String, detail: String, bold: Bool = false) -> some View {
        Button { choose(way) } label: {
            HStack(spacing: 12) {
                IconTile(systemImage: systemImage, foreground: color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: title).fontWeight(bold ? .semibold : .regular).foregroundStyle(Palette.ink)
                    Text(verbatim: detail).font(.footnote).foregroundStyle(Palette.ink2)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.chevron)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Invitar a conectar (canvas `Main` · antes, `BancaVacia`)

/// Tarjeta «Conecta tu banco» de Banca antes de conectar ninguno; la «×» la quita en este aparato.
struct BankInviteCard: View {
    let connect: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                BankInviteTile()
                VStack(alignment: .leading, spacing: 3) {
                    Text("Conecta tu banco").font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Los movimientos llegan solos a «Por revisar», sin bajar archivos. Solo lectura: Chirogra no mueve dinero.")
                        .font(.subheadline).foregroundStyle(Palette.ink2)
                }
                Spacer(minLength: 0)
                Button("Ahora no", systemImage: "xmark", action: dismiss)
                    .labelStyle(.iconOnly)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ink2)
                    .frame(width: Metrics.target, height: Metrics.target)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                    .padding(.top, -10).padding(.trailing, -10)
            }
            Button(action: connect) { Label("Conectar banco", systemImage: "link") }.buttonStyle(.primary)
        }
        .padding(16)
    }
}

/// Cuadro de Tinta con el eslabón (36 pt).
private struct BankInviteTile: View {
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 36

    var body: some View {
        Image(systemName: "link")
            .font(.system(size: side * 0.5, weight: .medium))
            .foregroundStyle(Palette.onBrandFill)
            .frame(width: side, height: side)
            .background(Palette.brandFill, in: RoundedRectangle(cornerRadius: side * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Banca sin cuentas de banco (canvas `BancaVacia`): conectar o importar.
struct BankEmptyCard: View {
    let connect: () -> Void
    let importFile: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "building.columns")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Palette.ink2)
                .padding(.bottom, 6)
                .accessibilityHidden(true)
            Text("Aún no hay cuentas de banco").font(.title3.bold()).foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Conecta tu banco y los movimientos llegan solos a «Por revisar». Tú solo dices si cada uno es gasto, cobro o traspaso.")
                .font(.subheadline).foregroundStyle(Palette.ink2)
                .frame(maxWidth: 290)
            Button(action: connect) { Label("Conectar banco", systemImage: "link") }
                .buttonStyle(.primary)
                .padding(.top, 14)
            Button("Importar CSV u OFX", action: importFile)
                .buttonStyle(.plain)
                .foregroundStyle(Palette.brand)
                .frame(minHeight: Metrics.target)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 14).padding(.bottom, 2)
    }
}

// MARK: - Inicio: un banco pide volver a entrar (canvas `InicioAviso`)

/// Tarjeta de Inicio cuando un banco dejó de traer movimientos porque pide volver a entrar (sin eso no llega nada nuevo)
/// o, sin plan con banco, cuándo se desconectan (canvas `InicioAviso` e `InicioSinPlan30`).
struct BankLoginHomeCard: View {
    /// Márgenes de la tarjeta (solo cuando se ve: sin aviso no ocupa nada).
    var insets = EdgeInsets(top: 8, leading: Metrics.gutter, bottom: 0, trailing: Metrics.gutter)
    @CompanyQuery(filter: #Predicate<BankConnection> { $0.statusRaw == "needsLogin" }, sort: \BankConnection.connectedAt)
    private var waiting: [BankConnection]
    @CompanyQuery(sort: \BankConnection.connectedAt) private var connections: [BankConnection]
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @State private var sync = BankFeedSync.shared
    @State private var reconnecting: BankConnection?
    @State private var showsBanking = false
    @State private var showsPlans = false

    /// Sin plan con banco y con la fecha en que se desconectan.
    private var planEnds: Date? {
        guard let date = sync.disconnectDate else { return nil }
        let paused = connections.contains { connection in
            guard connection.status != .disconnected, sync.access(to: connection) == .full else { return false }
            if case .paused = sync.liveState(of: connection) { return true }
            return false
        }
        return paused ? date : nil
    }

    var body: some View {
        if let connection = waiting.first(where: { sync.isMine($0) }) {
            card(leading: AnyView(BankLogo(connection: connection, size: 36)), dot: Palette.orange, color: Palette.warning,
                 kicker: String(localized: "Pide volver a entrar"),
                 title: String(localized: "\(connection.institutionName) dejó de enviar movimientos"),
                 detail: detail(connection), action: String(localized: "Volver a entrar")) { reconnecting = connection }
        } else if let date = planEnds {
            let days = max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now),
                                                              to: Calendar.current.startOfDay(for: date)).day ?? 0)
            card(leading: AnyView(IconTile(systemImage: "pause", foreground: Palette.gray)), dot: Palette.orange, color: Palette.warning,
                 kicker: days == 1 ? String(localized: "En pausa · falta 1 día") : String(localized: "En pausa · faltan \(days) días"),
                 title: String(localized: "Tus bancos se desconectan el \(date.dayMonth)"),
                 detail: String(localized: "Lo que ya llegó se queda en tus libros. Si vuelves a un plan con banco antes, siguen conectados."),
                 action: String(localized: "Ver planes")) { showsPlans = true }
        }
    }

    private func card(leading: AnyView, dot: Color, color: Color, kicker: String, title: String, detail: String,
                      action: String, run: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                leading
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        StatusDot(color: dot)
                        Text(verbatim: kicker).foregroundStyle(color)
                    }
                    .font(.footnote)
                    Text(verbatim: title).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                    Text(verbatim: detail).font(.subheadline).foregroundStyle(Palette.ink2)
                }
                .accessibilityElement(children: .combine)
            }
            Button(action, action: run).buttonStyle(.primary)
            Button("Ver en Banca") { showsBanking = true }
                .buttonStyle(.plain).foregroundStyle(Palette.brand)
                .frame(maxWidth: .infinity, minHeight: Metrics.target)
        }
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .padding(insets)
        .sheet(item: $reconnecting) { BankConnectFlow(reconnect: $0) }
        .sheet(isPresented: $showsPlans) {
            BankPlansSheet(origin: .connect) { showsPlans = false }
        }
        .navigationDestination(isPresented: $showsBanking) { ConnectedBanksView() }
    }

    /// «Desde el 28 nov no llega nada nuevo de Tarjeta ••1177. Entra otra vez y se pone al día sola.»
    private func detail(_ connection: BankConnection) -> String {
        let ids = Set(feeds.filter { $0.connectionID == connection.id }.compactMap(\.accountID))
        let names = ListFormatter.localizedString(byJoining: accounts.filter { ids.contains($0.id) }.map(\.maskedName))
        let since = (connection.lastSyncAt ?? connection.connectedAt).dayMonth
        return names.isEmpty
            ? String(localized: "Desde el \(since) no llega nada nuevo. Entra otra vez y se pone al día sola.")
            : String(localized: "Desde el \(since) no llega nada nuevo de \(names). Entra otra vez y se pone al día sola.")
    }
}

// MARK: - Ficha de la cuenta: el saldo según el banco (canvas `CuentaFicha`)

/// En la ficha de una cuenta conectada: «Saldo según el banco · ● Al día · hace 5 min», la diferencia con los libros
/// explicada (casi siempre, lo que sigue en «Por revisar») y la fila del banco conectado. Si «Por revisar» no explica toda
/// la diferencia, cómo encontrar el resto (canvas `FichaNoCuadra`); en la tarjeta, lo que se debe (`FichaTarjeta`).
struct BankBalanceSections: View {
    let account: Account
    /// Saldo en libros con el signo de la cuenta (lo que se debe, en positivo, en la tarjeta), como el de la ficha.
    let booksBalance: Int64
    /// En la conciliación (canvas `Conciliar`, «Hoy»): solo el saldo según el banco, el de los libros y la diferencia.
    var todayOnly = false
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \BankConnection.connectedAt) private var connections: [BankConnection]
    @CompanyQuery(filter: BankTransaction.visible(#Predicate { $0.statusRaw == "toReview" })) private var pending: [BankTransaction]
    @CompanyQuery(filter: #Predicate<JournalEntry> { $0.sourceRaw == "opening" }) private var openings: [JournalEntry]
    @State private var sync = BankFeedSync.shared

    private typealias Gap = BankBalanceGap

    var body: some View {
        let feed = BankFeedRules.feed(for: account.id, feeds: feeds, connections: connections)
        if todayOnly {
            if let feed, let connection = connections.first(where: { $0.id == feed.connectionID && $0.status != .disconnected }),
               let bank = feed.currentBalance {
                Section {
                    balanceRows(bank: bank, gap: gap(bank: bank), feed: feed, connection: connection)
                } header: {
                    SectionLabel(text: String(localized: "Hoy"))
                }
            }
        } else if let feed, let connection = connections.first(where: { $0.id == feed.connectionID && $0.status != .disconnected }) {
            let gap = feed.currentBalance.map { gap(bank: $0) }
            Section {
                if let bank = feed.currentBalance, let gap {
                    balanceRows(bank: bank, gap: gap, feed: feed, connection: connection)
                }
            }
            if let gap, gap.difference != 0, !gap.explained {
                howToFind(gap, feed: feed, connection: connection)
            }
            Section {
                NavigationLink { BankDetailView.page(connection) } label: {
                    HStack(spacing: 12) {
                        BankLogo(connection: connection, size: Metrics.iconTile)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: connection.institutionName).foregroundStyle(Palette.ink)
                            Text("Trae movimientos desde el \(feed.importFrom.formatted(.appDateTime.day().month(.abbreviated).year()))")
                                .font(.footnote).foregroundStyle(Palette.ink2)
                        }
                    }
                }
            } header: {
                SectionLabel(text: String(localized: "Banco conectado"))
            }
        }
    }

    private var liability: Bool { account.type == .liability }

    private func gap(bank: Int64) -> Gap {
        Gap(account: account, booksBalance: booksBalance, bank: bank, pending: pending)
    }

    @ViewBuilder
    private func balanceRows(bank: Int64, gap: Gap, feed: BankFeed, connection: BankConnection) -> some View {
        let state = sync.liveState(of: connection)
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(liability ? "Debes, según el banco" : "Saldo según el banco").foregroundStyle(Palette.ink)
                BankStateLine(state: state)
            }
            Spacer(minLength: 8)
            Text(Money(minorUnits: bank).formatted()).monospacedDigit().foregroundStyle(Palette.ink)
        }
        .accessibilityElement(children: .combine)
        if todayOnly {
            LabeledContent("Saldo en libros", value: Money(minorUnits: booksBalance).formatted()).monospacedDigit()
        }
        if gap.difference == 0 {
            HStack(spacing: 5) {
                StatusDot(color: Palette.green)
                Text("Tus libros y el banco coinciden").foregroundStyle(Palette.positive)
            }
            .font(.subheadline)
        } else {
            LabeledContent("Diferencia", value: Money(minorUnits: abs(gap.difference)).formatted()).monospacedDigit()
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: gap.explanation(from: feed.importFrom))
                    .font(.subheadline).foregroundStyle(Palette.ink2)
                if !gap.pending.isEmpty {
                    NavigationLink {
                        BankInboxScreen()
                    } label: {
                        Text(gap.pending.count == 1 ? String(localized: "Revisar el movimiento")
                             : String(localized: "Revisar los \(gap.pending.count) movimientos"))
                            .foregroundStyle(Palette.brand)
                    }
                }
            }
        }
    }

    /// «Cómo encontrar los $230.00 que faltan» (canvas `FichaNoCuadra`): conciliar el mes, traer desde antes y el saldo
    /// inicial.
    private func howToFind(_ gap: Gap, feed: BankFeed, connection: BankConnection) -> some View {
        let amount = Money(minorUnits: abs(gap.rest)).formatted()
        let month = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
        let opening = openings.first { entry in (entry.lines ?? []).contains { $0.account?.id == account.id } }
        return Section {
            NavigationLink { ReconciliationView(account: account) } label: {
                howRow("checklist", color: Palette.teal, title: String(localized: "Conciliar \(month.formatted(.dateTime.month(.wide)))"),
                       detail: String(localized: "Compara tus libros con el extracto, partida por partida. Es lo más seguro."), bold: true)
            }
            if sync.access(to: connection) == .full {
                NavigationLink { BankDetailView.page(connection) } label: {
                    howRow("calendar", color: Palette.gray, title: String(localized: "Traer desde antes del \(feed.importFrom.dayMonth)"),
                           detail: String(localized: "Si faltan movimientos anteriores a esa fecha."))
                }
            }
            if let opening {
                NavigationLink { JournalEntryDetailView(entry: opening) } label: {
                    howRow("flag", color: Palette.gray, title: String(localized: "Revisar el saldo inicial"),
                           detail: String(localized: "Si empezaste la cuenta con un saldo distinto al del banco."))
                }
            }
        } header: {
            SectionLabel(text: gap.rest > 0 ? String(localized: "Cómo encontrar los \(amount) que faltan")
                         : String(localized: "Cómo encontrar los \(amount) de más"))
        }
    }

    private func howRow(_ systemImage: String, color: Color, title: String, detail: String, bold: Bool = false) -> some View {
        HStack(spacing: 12) {
            IconTile(systemImage: systemImage, foreground: color)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title).fontWeight(bold ? .semibold : .regular).foregroundStyle(Palette.ink)
                Text(verbatim: detail).font(.footnote).foregroundStyle(Palette.ink2)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Lo que dice el banco frente a los libros de una cuenta conectada y cuánto de eso explica «Por revisar». Lo usan la
/// ficha de la cuenta (`BankBalanceSections`) y el inspector de la cuenta del Mac (`BankAccountInspector`).
#if os(macOS)
/// Mac: «Hoy» en el inspector de la conciliación (canvas `Conciliar`): el saldo según el banco con su estado, el de los
/// libros y la diferencia explicada. Sin banco conectado, nada.
struct BankTodayInspectorSection: View {
    let account: Account
    let booksBalance: Int64
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \BankConnection.connectedAt) private var connections: [BankConnection]
    @CompanyQuery(filter: BankTransaction.visible(#Predicate { $0.statusRaw == "toReview" })) private var pending: [BankTransaction]
    @State private var sync = BankFeedSync.shared

    var body: some View {
        if let feed = BankFeedRules.feed(for: account.id, feeds: feeds, connections: connections),
           let connection = connections.first(where: { $0.id == feed.connectionID && $0.status != .disconnected }),
           let bank = feed.currentBalance {
            let gap = BankBalanceGap(account: account, booksBalance: booksBalance, bank: bank, pending: pending)
            MacInspectorSection(title: String(localized: "Hoy")) {
                VStack(alignment: .leading, spacing: 2) {
                    MacInspectorRow(label: account.type == .liability ? String(localized: "Debes, según el banco")
                                    : String(localized: "Saldo según el banco")) {
                        Text(Money(minorUnits: bank).formatted())
                    }
                    BankStateLine(state: sync.liveState(of: connection))
                }
                MacInspectorRow(String(localized: "Saldo en libros"), value: Money(minorUnits: booksBalance).formatted())
                if gap.difference == 0 {
                    HStack(spacing: 5) {
                        StatusDot(color: Palette.green)
                        Text("Tus libros y el banco coinciden").foregroundStyle(Palette.positive)
                    }
                    .font(.subheadline)
                    .frame(minHeight: 26)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        MacInspectorRow(String(localized: "Diferencia"), value: Money(minorUnits: abs(gap.difference)).formatted(), bold: true)
                        Text(verbatim: gap.explanation(from: feed.importFrom))
                            .font(.subheadline).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.bottom, 4)
                }
            }
        }
    }
}
#endif

struct BankBalanceGap {
    /// Banco − libros, con el signo de la cuenta (en la tarjeta, lo que se debe).
    let difference: Int64
    /// Lo de esta cuenta que sigue en «Por revisar».
    let pending: [BankTransaction]
    /// Lo que cambiaría el saldo en libros si se aceptara lo pendiente.
    let pendingEffect: Int64
    let liability: Bool
    var explained: Bool { !pending.isEmpty && pendingEffect == difference }
    /// Lo que «Por revisar» no explica.
    var rest: Int64 { difference - pendingEffect }

    /// `booksBalance` y `bank` con el signo de la cuenta (lo que se debe, en positivo, en la tarjeta); `pending`, todo lo
    /// que sigue por revisar (aquí se queda con lo de esta cuenta).
    init(account: Account, booksBalance: Int64, bank: Int64, pending all: [BankTransaction]) {
        liability = account.type == .liability
        pending = all.filter { $0.accountID == account.id }
        // Lo que falta en los libros: en la tarjeta (pasivo) un cargo resta en el banco y suma a lo que se debe.
        let liability = liability
        pendingEffect = pending.reduce(Int64(0)) { $0 + (liability ? -$1.amount : $1.amount) }
        difference = bank - booksBalance
    }

    func explanation(from: Date) -> String {
        let amount = Money(minorUnits: abs(difference)).formatted()
        let lead: String = switch (liability, difference > 0) {
        case (false, true): String(localized: "El banco tiene \(amount) más que tus libros.")
        case (false, false): String(localized: "El banco tiene \(amount) menos que tus libros.")
        case (true, true): String(localized: "Según el banco debes \(amount) más que en tus libros.")
        case (true, false): String(localized: "Según el banco debes \(amount) menos que en tus libros.")
        }
        let count = pending.count
        if explained {
            // En la tarjeta, «los 2 cargos de esta tarjeta» si todo lo pendiente son cargos.
            let charges = liability && pending.allSatisfy { $0.amount < 0 }
            let tail: String = switch (liability, charges, count == 1) {
            case (true, true, true): String(localized: "Coincide con el cargo de esta tarjeta que sigue en «Por revisar».")
            case (true, true, false): String(localized: "Coincide con los \(count) cargos de esta tarjeta que siguen en «Por revisar».")
            case (true, false, true): String(localized: "Coincide con el movimiento de esta tarjeta que sigue en «Por revisar».")
            case (true, false, false): String(localized: "Coincide con los \(count) movimientos de esta tarjeta que siguen en «Por revisar».")
            case (false, _, true): String(localized: "Coincide con el movimiento de esta cuenta que sigue en «Por revisar».")
            case (false, _, false): String(localized: "Coincide con los \(count) movimientos de esta cuenta que siguen en «Por revisar».")
            }
            return lead + " " + tail
        }
        let since = from.dayMonth
        let restText = Money(minorUnits: abs(rest)).formatted()
        if count > 0 {
            let part = Money(minorUnits: abs(pendingEffect)).formatted()
            let pendingText = count == 1
                ? String(localized: "\(part) son 1 movimiento que sigue en «Por revisar».")
                : String(localized: "\(part) son los \(count) movimientos que siguen en «Por revisar».")
            return lead + " " + pendingText + " " + String(localized: "Los otros \(restText) no están ahí: suelen ser movimientos anteriores al \(since), la fecha desde la que se trae este banco, o un saldo inicial distinto.")
        }
        return lead + " " + String(localized: "No está en «Por revisar»: suele ser algo anterior al \(since), la fecha desde la que se trae este banco, o un saldo inicial distinto.")
    }
}

/// «● 2 · Al día», «● 1 pide entrar», «● En pausa»: el resumen de los bancos en la fila «Bancos conectados». `nil` sin
/// bancos.
struct BankConnectionsSummary {
    let color: Color
    let text: String
    /// Sin el estado, cuando no cabe («2 · Al día» → «2»); el punto de color sigue diciendo cómo están.
    private(set) var short: String?

    /// Las formas del texto, de la larga a la corta, para `ViewThatFits`.
    var forms: [String] { [text] + (short.map { [$0] } ?? []) }

    @MainActor
    init?(connections: [BankConnection], sync: BankFeedSync) {
        guard !connections.isEmpty else { return nil }
        let states = connections.map { sync.liveState(of: $0) }
        let reentry = states.filter { $0 == .needsLogin }.count
        if connections.contains(where: { sync.access(to: $0) == .noSession }) {
            // Canvas `BancaSinSesion`: «● 2 · solo ver».
            (color, text) = (Palette.gray, String(localized: "\(connections.count) · solo ver"))
            short = "\(connections.count)"
        } else if reentry > 0 {
            (color, text) = (Palette.orange, String(localized: "\(reentry) pide entrar"))
        } else if states.contains(where: { if case .paused = $0 { true } else { false } }) {
            // Con la fecha en que se desconectan (canvas `BancaSinPlan30`: «● Hasta el 30 dic»).
            if let date = sync.disconnectDate {
                (color, text) = (Palette.orange, String(localized: "Hasta el \(date.dayMonth)"))
            } else {
                (color, text) = (Palette.gray, String(localized: "En pausa"))
            }
        } else if let count = Optional(connections.filter { sync.hasNewAccounts($0) }.count), count > 0 {
            (color, text) = (Palette.blue, count == 1 ? String(localized: "1 cuenta nueva") : String(localized: "\(count) cuentas nuevas"))
        } else if states.allSatisfy({ if case .upToDate = $0 { true } else { false } }) {
            (color, text) = (Palette.green, String(localized: "\(connections.count) · Al día"))
            short = "\(connections.count)"
        } else {
            (color, text) = (states.first?.dot ?? Palette.gray, "\(connections.count)")
        }
    }
}
