import ChirograCore
import ChirograData
import Foundation
import SwiftData
import UserNotifications
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Traer los movimientos de los bancos conectados (1.5, docs/PLAN-1.5.md)
//
// Para cada banco: pedir lo nuevo al servidor, escribirlo en los libros (`applyPlaidSync`) y confirmar el turno. Si la
// app se cae antes de confirmar, la siguiente vez llega lo mismo y los libros lo saltan. Mientras otro aparato trae los
// movimientos de un banco, este recibe `busy` y los verá llegar por iCloud.

@MainActor @Observable
final class BankFeedSync {
    static let shared = BankFeedSync()

    /// Los bancos (`serverID`) que se están trayendo ahora.
    private(set) var syncing = Set<String>()
    /// El último problema de cada banco (sin conexión, sin plan, otro aparato…), hasta que vuelva a ir bien.
    private(set) var problems: [String: BankServerError] = [:]
    /// Lo que dejó la última sincronización de cada banco.
    private(set) var lastSummary: [String: PlaidSyncSummary] = [:]
    /// La última sincronización automática de cada empresa (revisión 3: era una para todas, y al cambiar de empresa la
    /// otra no se ponía al día hasta 15 minutos después).
    @ObservationIgnored private var lastAutomatic: [UUID: Date] = [:]
    /// Bancos recién conectados (`serverID`) cuyo primer historial se está esperando, y cuántos movimientos van llegando.
    private(set) var firstFetch: [String: FirstFetch] = [:]

    struct FirstFetch: Equatable {
        var added = 0
        var done = false
    }

    /// La sincronización automática (al abrir Banca o volver a la app) se hace como mucho cada 15 minutos.
    static let automaticInterval: TimeInterval = 15 * 60

    /// El usuario con el que este aparato habla con el servidor (`""` en las pruebas sin sesión).
    var currentOwner: String { ChirograAccount.shared.session?.userID ?? (BankServer.testSecret != nil ? "" : "-") }

    /// Si este aparato puede traer los movimientos de este banco: mismo ambiente y misma cuenta de Chirogra que lo
    /// conectó. Uno conectado con otra cuenta se deja como está.
    func isMine(_ connection: BankConnection) -> Bool {
        #if DEBUG
        if let forced = QABankAccess.forced(connection) { return forced == .full }
        #endif
        return connection.environment == BankServer.environment.rawValue && connection.ownerID == currentOwner
    }

    /// Qué puede hacer este aparato con un banco (canvas, página 5.1).
    enum Access: Equatable {
        /// Lo conectó esta cuenta de Chirogra: se actualiza, se cambia y se desconecta desde aquí.
        case full
        /// Este aparato no tiene sesión: sus movimientos llegan por iCloud, pero para tocarlo hay que iniciar sesión.
        case noSession
        /// Lo conectó otra cuenta de Chirogra (otro Apple ID, p. ej. el socio): se ve, pero no se toca.
        case otherAccount
    }

    func access(to connection: BankConnection) -> Access {
        #if DEBUG
        if let forced = QABankAccess.forced(connection) { return forced }
        #endif
        if isMine(connection) { return .full }
        // Sin sesión no se sabe con qué Apple ID se conectó: se supone que es de la persona (el caso de siempre).
        if !ChirograAccount.shared.isSignedIn, BankServer.testSecret == nil { return .noSession }
        return .otherAccount
    }

    /// «Ahora no» en el aviso «Sin sesión en este iPhone» de Banca: no vuelve a salir en este aparato.
    var noSessionNoticeHidden = UserDefaults.standard.bool(forKey: "banca.avisoSinSesion.oculto") {
        didSet { UserDefaults.standard.set(noSessionNoticeHidden, forKey: "banca.avisoSinSesion.oculto") }
    }

    // MARK: Lo que dice el servidor además del estado (canvas 1.5, páginas 5.3 y 5.7)

    /// Bancos (`serverID`) con cuentas que aún no se compartieron (aviso de Plaid).
    private(set) var newAccounts: Set<String> = []
    /// QA: forzados por `-qa.bancoCuentaNueva` y `-qa.bancoPlanVence` (mandan sobre lo que diga el servidor).
    @ObservationIgnored private var qaNewAccounts = false
    @ObservationIgnored private var qaPlanExpires: Date?
    /// «Ahora no» en el aviso de cuenta nueva: no vuelve a salir para ese banco en este aparato.
    var hiddenNewAccounts: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "banca.cuentaNueva.oculta") ?? []) {
        didSet { UserDefaults.standard.set(Array(hiddenNewAccounts), forKey: "banca.cuentaNueva.oculta") }
    }
    /// Cuándo venció el último plan con banco que vio el servidor (`nil` si nunca lo vio).
    private(set) var planExpires: Date?
    /// Bancos (`serverID`) que el servidor desconectó por pasar 30 días sin plan con banco, y cuándo. Se guarda en el
    /// aparato: el servidor solo los recuerda unos meses.
    private(set) var planDisconnectedAt: [String: Date] = (UserDefaults.standard.dictionary(forKey: "banca.desconectadosSinPlan")
        as? [String: Date]) ?? [:] {
        didSet { UserDefaults.standard.set(planDisconnectedAt, forKey: "banca.desconectadosSinPlan") }
    }

    /// Tras bajar a un plan con menos bancos, los de esta cuenta que pasan del tope y cuándo se desconectan (`nil` si
    /// caben todos).
    private(set) var overLimit: BankServer.OverLimit?

    /// Días sin plan con banco hasta que el servidor desconecta los bancos (decisión del usuario del 6-dic).
    static let daysWithoutPlan = 30

    /// Cuándo se desconectan los bancos si no vuelve a un plan con banco (`nil` si no se sabe).
    var disconnectDate: Date? {
        (qaPlanExpires ?? planExpires).flatMap { Calendar.current.date(byAdding: .day, value: Self.daysWithoutPlan, to: $0) }
    }

    func hasNewAccounts(_ connection: BankConnection) -> Bool {
        access(to: connection) == .full && (qaNewAccounts || newAccounts.contains(connection.serverID))
    }

    /// Trae lo nuevo de todos los bancos conectados de la empresa abierta. Va en su propia tarea: si la pantalla que lo
    /// pidió se va (su `.task` se cancela), la sincronización sigue (si no, la cancelación salía como «Sin conexión»).
    func syncAll(context: ModelContext, automatic: Bool = false) async {
        await Task { await syncAllNow(context: context, automatic: automatic) }.value
    }

    private func syncAllNow(context: ModelContext, automatic: Bool) async {
        let books = Self.pinned(Bookkeeper(context: context))
        let company = books.companyID ?? UUID()
        if automatic, let last = lastAutomatic[company], Date().timeIntervalSince(last) < Self.automaticInterval { return }
        guard let connections = try? books.bankConnections().filter(isMine), !connections.isEmpty else { return }
        lastAutomatic[company] = Date()
        await refreshStatuses(books: books)
        let active = connections.filter { $0.status == .active }
        for connection in active {
            if needsMerchantFill(connection, books: books) {
                if await restart(connection, books: books) { merchantFilled.insert(connection.serverID) }
            } else {
                await sync(connection, books: books)
            }
        }
        // Solo en las cuentas de los libros de los bancos que se acaban de traer (antes leía todo lo de Plaid).
        let touched = Set(active.flatMap { (try? books.bankFeeds(of: $0)) ?? [] }.compactMap(\.accountID))
        _ = try? books.removeDuplicatePlaidTransactions(accounts: touched)
    }

    // MARK: Logos de lo que llegó antes (build 81)

    /// Bancos (`serverID`) a los que este aparato ya les volvió a pedir el historial para poner el logo y la categoría
    /// del comercio a lo que llegó antes del esquema 8: se hace una sola vez por banco.
    @ObservationIgnored private var merchantFilled = Set(UserDefaults.standard.stringArray(forKey: "banca.logosRellenados") ?? []) {
        didSet { UserDefaults.standard.set(Array(merchantFilled), forKey: "banca.logosRellenados") }
    }

    /// Hay que volver a pedir el historial de este banco: aún no se hizo en este aparato y tiene movimientos sin logo ni
    /// categoría del comercio. Si no tiene ninguno (conectado ya con el esquema 8), queda apuntado como hecho.
    private func needsMerchantFill(_ connection: BankConnection, books: Bookkeeper) -> Bool {
        guard !merchantFilled.contains(connection.serverID) else { return false }
        if ((try? books.plaidTransactionsLackingMerchantInfo(of: connection)) ?? 0) > 0 { return true }
        merchantFilled.insert(connection.serverID)
        return false
    }

    /// Recién conectado: Plaid tarda de segundos a minutos en tener el historial (la primera vuelta suele llegar vacía).
    /// Insiste cada 10 segundos, hasta unos 3 minutos, hasta que el historial está completo y algo llegó. Sigue aunque se
    /// cierre la hoja («Seguir en Banca»): Banca enseña «Trayendo el historial» mientras tanto.
    func fetchFirstHistory(_ connection: BankConnection, context: ModelContext) {
        let id = connection.serverID
        if let running = firstFetch[id], !running.done { return }
        firstFetch[id] = FirstFetch()
        Task { @MainActor in
            #if os(iOS)
            // Si la persona sale de la app mientras llega, un rato más para terminar y avisar.
            let background = UIApplication.shared.beginBackgroundTask(withName: "Historial del banco")
            defer { UIApplication.shared.endBackgroundTask(background) }
            #endif
            let books = Self.pinned(Bookkeeper(context: context), to: connection)
            for attempt in 0..<18 {
                if attempt > 0 { try? await Task.sleep(for: .seconds(10)) }
                if let summary = await sync(connection, books: books) { firstFetch[id]?.added += summary.added }
                let added = firstFetch[id]?.added ?? 0
                if connection.history != .fetching, added > 0 || attempt >= 2 { break }
                if connection.status != .active || problems[id] != nil && problems[id] != .busy { break }
            }
            firstFetch[id]?.done = true
            await Self.notifyArrived(firstFetch[id]?.added ?? 0, connection: connection, books: books)
        }
    }

    /// «Llegaron 38 movimientos de Ribera Bank a «Por revisar».» (canvas 1.5, `Notis`): al terminar de traer el historial,
    /// como promete «Trayendo…», si Chirogra ya no está a la vista y llegó algo. Al tocarla, Banca › Por revisar.
    static let arrivedPrefix = "chirogra.banco.llegaron."

    /// Como mucho un aviso al día por banco (canvas `Notis`).
    private static func notifiedToday(_ connection: BankConnection) -> Bool {
        let key = "banca.avisoLlegaron.\(connection.serverID)"
        let today = Calendar.current.startOfDay(for: .now)
        if let last = UserDefaults.standard.object(forKey: key) as? Date, last >= today { return true }
        UserDefaults.standard.set(Date.now, forKey: key)
        return false
    }

    static func notifyArrived(_ count: Int, connection: BankConnection, books: Bookkeeper) async {
        guard count > 0, !appIsActive, !notifiedToday(connection) else { return }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = (try? books.company())?.displayName ?? "Chirogra"
        content.body = count == 1
            ? String(localized: "Llegó 1 movimiento de \(connection.institutionName) a «Por revisar».")
            : String(localized: "Llegaron \(count) movimientos de \(connection.institutionName) a «Por revisar».")
        content.sound = .default
        content.userInfo = ["empresa": ((try? books.company())?.id.uuidString ?? ""), "ruta": "porRevisar"]
        try? await center.add(UNNotificationRequest(identifier: arrivedPrefix + connection.serverID, content: content, trigger: nil))
    }

    private static var appIsActive: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState == .active
        #elseif os(macOS)
        NSApplication.shared.isActive
        #else
        true
        #endif
    }

    /// El historial de este banco aún está llegando (recién conectado).
    func isFetchingHistory(_ connection: BankConnection) -> Bool {
        if let running = firstFetch[connection.serverID] { return !running.done }
        return false
    }

    /// Trae lo nuevo de un banco y lo escribe en los libros.
    @discardableResult
    func sync(_ connection: BankConnection, books: Bookkeeper) async -> PlaidSyncSummary? {
        await Task { await syncNow(connection, books: books) }.value
    }

    private func syncNow(_ connection: BankConnection, books: Bookkeeper) async -> PlaidSyncSummary? {
        let id = connection.serverID
        guard isMine(connection), !syncing.contains(id) else { return nil }
        let books = Self.pinned(books, to: connection)
        syncing.insert(id)
        defer { syncing.remove(id) }
        do {
            let page = try await BankServer.sync(serverID: id)
            let summary = try books.applyPlaidSync(page, to: connection)
            do {
                try await BankServer.confirm(serverID: id, turn: page.turn)
            } catch BankServerError.turnExpired {
                // Otro aparato sincronizó mientras tanto: lo escrito vale y no se repetirá.
            }
            problems[id] = nil
            lastSummary[id] = summary
            // Alta con «Conectar mi banco al terminar»: con todo el historial, el saldo inicial según el banco.
            BankSetupConnect.applyIfPending(connection, books: books)
            return summary
        } catch BankServerError.needsLogin {
            try? books.markBankConnection(connection, status: .needsLogin, errorCode: "ITEM_LOGIN_REQUIRED")
            problems[id] = .needsLogin
        } catch BankServerError.notFound {
            // Se desconectó desde otro aparato de esta misma cuenta.
            try? books.disconnectBankConnection(connection)
            problems[id] = nil
        } catch let error as BankServerError {
            problems[id] = error
        } catch is CancellationError {
            // No pasó nada malo: se vuelve a intentar la próxima vez.
        } catch {
            problems[id] = .server
        }
        return nil
    }

    /// Lo que dice el servidor de cada banco de esta cuenta: estado y cómo va el historial. Los que el servidor ya no
    /// tiene se desconectaron desde otro aparato. De todas las empresas: el servidor las da todas (revisión 3: los de
    /// las demás no se ponían al día hasta abrirlas).
    func refreshStatuses(books: Bookkeeper) async {
        #if DEBUG
        // Con `-qa.bancoDesconectados 1`, lo que dice el servidor no devuelve los bancos a activos.
        if UserDefaults.standard.bool(forKey: "qa.bancoDesconectados") { return }
        #endif
        guard let snapshot = try? await BankServer.snapshot() else { return }
        let byID = Dictionary(snapshot.connections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        newAccounts = snapshot.newAccounts
        hiddenNewAccounts.formIntersection(snapshot.newAccounts)
        planExpires = snapshot.planExpires
        overLimit = snapshot.overLimit
        for (id, date) in snapshot.planDisconnected { planDisconnectedAt[id] = date }
        let all = (try? books.context.fetch(FetchDescriptor<BankConnection>())) ?? []
        for connection in all where connection.status != .disconnected && isMine(connection) {
            let books = Self.pinned(books, to: connection)
            if let info = byID[connection.serverID] {
                try? books.updateBankConnection(connection, from: info)
            } else {
                try? books.disconnectBankConnection(connection)
                // Por pasar 30 días sin plan con banco (canvas `BancaDesconectados`).
                if snapshot.planDisconnected[connection.serverID] != nil {
                    try? books.markBankConnection(connection, status: .disconnected, errorCode: Self.noPlanCode)
                } else if snapshot.overLimitDisconnected[connection.serverID] != nil {
                    try? books.markBankConnection(connection, status: .disconnected, errorCode: Self.overLimitCode)
                }
            }
        }
    }

    /// Los libros de la empresa de este banco, fijos para toda la operación. `Bookkeeper(context:)` sigue a la empresa
    /// abierta en cada llamada: si se cambiaba de empresa a mitad de una sincronización (el primer historial tarda hasta
    /// 3 minutos), lo traído se buscaba en la otra empresa, se saltaba, y el servidor lo daba por entregado: se perdía
    /// (revisión del 9-dic). Todo banco tiene empresa (llegaron con el esquema 7); si no, se fija la abierta ahora.
    static func pinned(_ books: Bookkeeper, to connection: BankConnection) -> Bookkeeper {
        if let id = connection.companyID { return books.forCompany(id) }
        return pinned(books)
    }

    /// Los libros de la empresa de una cuenta de los libros (sin empresa, huérfana: la abierta ahora), fijos.
    static func pinned(_ books: Bookkeeper, to account: Account) -> Bookkeeper {
        if let id = account.companyID { return books.forCompany(id) }
        return pinned(books)
    }

    /// La empresa abierta ahora, fija.
    static func pinned(_ books: Bookkeeper) -> Bookkeeper {
        guard books.companyID == nil, let id = try? books.resolvedCompanyID() else { return books }
        return books.forCompany(id)
    }

    /// `lastErrorCode` de un banco desconectado por pasar 30 días sin plan con banco.
    static let noPlanCode = "SIN_PLAN"
    /// `lastErrorCode` de un banco desconectado por pasar del tope del plan tras bajar de plan.
    static let overLimitCode = "TOPE_DEL_PLAN"

    /// El servidor lo desconectó por pasar 30 días sin plan con banco (lo sabe cualquier aparato por iCloud).
    func isPlanDisconnected(_ connection: BankConnection) -> Bool {
        connection.status == .disconnected
            && (connection.lastErrorCode == Self.noPlanCode || planDisconnectedAt[connection.serverID] != nil)
    }

    /// Cuándo se desconectó por falta de plan, si este aparato lo supo del servidor.
    func planDisconnectionDate(of connection: BankConnection) -> Date? {
        isPlanDisconnected(connection) ? planDisconnectedAt[connection.serverID] : nil
    }

    /// Vuelve a traer todo el historial de un banco y lo escribe (la app salta lo que ya tiene y solo les pone el logo a
    /// los que no lo tenían): al traer una cuenta que antes no se traía, al poner «Traer desde» más atrás o para poner
    /// los logos a lo que llegó antes del esquema 8. Devuelve si el servidor lo aceptó (desde entonces, la siguiente
    /// sincronización de cualquier aparato trae todo).
    @discardableResult
    func restart(_ connection: BankConnection, accountsSeen: Bool = false, books: Bookkeeper) async -> Bool {
        guard isMine(connection) else { return false }
        let books = Self.pinned(books, to: connection)
        do {
            try await BankServer.restart(serverID: connection.serverID, accountsSeen: accountsSeen)
            if accountsSeen { newAccounts.remove(connection.serverID) }
        } catch let error as BankServerError {
            problems[connection.serverID] = error
            return false
        } catch {
            return false
        }
        await sync(connection, books: books)
        return true
    }

    /// Se eligieron las cuentas nuevas sin traer ninguna: se quita el aviso.
    func markAccountsSeen(_ connection: BankConnection) async {
        newAccounts.remove(connection.serverID)
        try? await BankServer.accountsSeen(serverID: connection.serverID)
    }

    #if DEBUG
    /// QA (`-qa.bancoCuentaNueva 1`, `-qa.bancoPlanVence <días>`, `-qa.bancoDesconectados 1`): los avisos de la página
    /// 5 sin esperar a Plaid ni a 30 días (el último deja los bancos desconectados en los libros del simulador).
    func applyQA(connections: [BankConnection], books: Bookkeeper) {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "qa.bancoDesconectados") {
            let date = Calendar.current.date(byAdding: .day, value: -6, to: .now) ?? .now
            for connection in connections where connection.status != .disconnected {
                try? books.disconnectBankConnection(connection)
                try? books.markBankConnection(connection, status: .disconnected, errorCode: Self.noPlanCode)
                planDisconnectedAt[connection.serverID] = date
            }
        }
        if defaults.bool(forKey: "qa.bancoCuentaNueva") { qaNewAccounts = true }
        if defaults.object(forKey: "qa.bancoPlanVence") != nil {
            qaPlanExpires = Calendar.current.date(byAdding: .day, value: -defaults.integer(forKey: "qa.bancoPlanVence"), to: .now)
            planExpires = qaPlanExpires
        }
    }
    #endif

    /// Desconecta un banco en el servidor (y en Plaid) y en los libros. Lo traído se queda. Uno conectado con otra
    /// cuenta de Chirogra no se puede desconectar desde aquí: en los libros dejaría de verse, pero Plaid lo seguiría
    /// cobrando.
    func disconnect(_ connection: BankConnection, books: Bookkeeper) async throws {
        guard isMine(connection) else { throw BankServerError.notSignedIn }
        let books = Self.pinned(books, to: connection)
        do {
            try await BankServer.disconnect(serverID: connection.serverID)
        } catch BankServerError.notFound {
            // Ya no estaba.
        }
        try books.disconnectBankConnection(connection)
        problems[connection.serverID] = nil
    }
}

#if DEBUG
/// QA de la página 5.1 en el simulador (donde no se puede iniciar sesión con Apple): `-qa.bancoAcceso sinsesion` deja
/// todos los bancos como de un aparato sin sesión; `-qa.bancoAcceso socio`, el último conectado como de otra cuenta.
@MainActor
enum QABankAccess {
    static func forced(_ connection: BankConnection) -> BankFeedSync.Access? {
        switch UserDefaults.standard.string(forKey: "qa.bancoAcceso") {
        case "sinsesion": return .noSession
        case "socio":
            let context = connection.modelContext
            let all = (try? context?.fetch(FetchDescriptor<BankConnection>(sortBy: [SortDescriptor(\.connectedAt)]))) ?? []
            let shown = all.filter { $0.companyID == connection.companyID && $0.status != .disconnected }
            return shown.count > 1 && shown.last?.id == connection.id ? .otherAccount : nil
        default: return nil
        }
    }
}
#endif
