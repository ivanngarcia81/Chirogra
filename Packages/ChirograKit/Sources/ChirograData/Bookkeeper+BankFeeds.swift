import ChirograCore
import Foundation
import SwiftData

// MARK: - El banco con Plaid en los libros (1.5, docs/PLAN-1.5.md, docs/DATOS-V7.md)
//
// El servidor solo guarda la llave del banco y el cursor; lo que trae cada sincronización se escribe aquí y entra por el
// mismo camino que un extracto importado a mano (`importStatementLines`, fuente `.plaid`): no se repite lo que ya está
// (mismo `externalID` en la misma cuenta), pasa por las reglas y queda «Por revisar».

/// Lo que dejó una sincronización en los libros.
public struct PlaidSyncSummary: Equatable, Sendable {
    /// Movimientos nuevos en «Por revisar» (o ya registrados por una regla automática).
    public var added = 0
    /// Registrados solos por una regla automática (están también en `added`).
    public var autoApplied = 0
    /// Movimientos que el banco corrigió y que seguían por revisar.
    public var updated = 0
    /// Movimientos que el banco quitó y que seguían por revisar.
    public var removed = 0
    /// Ya estaban (los trajo otro aparato o una sincronización que no se confirmó).
    public var duplicates = 0
    /// De los que ya estaban, a cuántos se les puso el logo y la categoría del comercio (traídos antes del esquema 8).
    public var merchantFilled = 0
    /// De cuentas que no se traen o de antes de «Traer desde».
    public var skipped = 0

    public init() {}
}

extension Bookkeeper {

    // MARK: Conexiones y cuentas del banco

    /// Los bancos conectados de la empresa, del más antiguo al más nuevo.
    public func bankConnections(includeDisconnected: Bool = false) throws -> [BankConnection] {
        let all = try fetch(BankConnection.self, sortBy: [SortDescriptor(\.connectedAt)])
        return includeDisconnected ? all : all.filter { $0.status != .disconnected }
    }

    public func bankConnection(serverID: String) throws -> BankConnection? {
        try fetch(BankConnection.self, #Predicate { $0.serverID == serverID }, limit: 1).first
    }

    /// Las cuentas de un banco conectado (o de todos), en el orden en que llegaron.
    public func bankFeeds(of connection: BankConnection? = nil) throws -> [BankFeed] {
        let connectionID: UUID? = connection?.id
        let filter = connection != nil
        return try fetch(BankFeed.self, #Predicate { !filter || $0.connectionID == connectionID },
                         sortBy: [SortDescriptor(\.createdAt), SortDescriptor(\.name)])
    }

    /// La cuenta del banco que trae movimientos a esta cuenta de los libros, si hay: la de un banco conectado (la misma
    /// regla que las pantallas, `BankFeedRules.feed`).
    public func bankFeed(for account: Account) throws -> BankFeed? {
        let accountID: UUID? = account.id
        let feeds = try fetch(BankFeed.self, #Predicate { $0.accountID == accountID })
        let live = try bankConnections()
        let active = Set(live.map(\.id))
        return BankFeedRules.feed(for: account.id, feeds: feeds.filter { $0.connectionID.map(active.contains) ?? false },
                                  connections: live)
    }

    /// Guarda un banco recién conectado y sus cuentas, todavía sin atar a los libros (eso lo elige la persona con
    /// `setBankFeed`). Si ya estaba (otro aparato lo guardó y llegó por iCloud), lo pone al día.
    @discardableResult
    public func addBankConnection(_ result: PlaidConnectResult, environment: BankConnectionEnvironment = .production,
                                  ownerID: String = "", now: Date = Date()) throws -> BankConnection {
        let connection: BankConnection
        if let existing = try bankConnection(serverID: result.connection.id) {
            connection = existing
        } else {
            connection = BankConnection(serverID: result.connection.id, institutionName: result.connection.institution,
                                        environment: environment, ownerID: ownerID)
            connection.connectedAt = now
            insert(connection)
        }
        connection.institutionName = result.connection.institution
        if let logo = Data(base64Encoded: result.logo), !logo.isEmpty { connection.logo = logo }
        connection.colorHex = result.color
        connection.status = .active
        connection.history = BankHistoryStatus(server: result.connection.history)
        try updateFeeds(of: connection, with: result.accounts, now: now)
        audit("BankConnection", connection.id, "connect",
              String(localized: "Banco conectado: \(connection.institutionName) (\(result.accounts.count) cuentas)"))
        try saveOrRollback()
        return connection
    }

    /// Crea las cuentas del banco que no estaban y pone al día los saldos de todas.
    private func updateFeeds(of connection: BankConnection, with accounts: [PlaidAccount], now: Date) throws {
        var feeds = Dictionary(try bankFeeds(of: connection).map { ($0.plaidAccountID, $0) }, uniquingKeysWith: { first, _ in first })
        for account in accounts {
            let feed: BankFeed
            if let existing = feeds[account.id] {
                feed = existing
            } else {
                feed = BankFeed(plaidAccountID: account.id, name: account.name, mask: account.mask, plaidType: account.type,
                                plaidSubtype: account.subtype)
                feed.connectionID = connection.id
                feed.importFrom = try suggestedImportStart(for: nil, today: now)
                insert(feed)
                feeds[account.id] = feed
            }
            feed.name = account.name
            feed.officialName = account.officialName
            if !account.mask.isEmpty { feed.mask = account.mask }
            feed.currency = account.currency
            feed.currentBalance = account.current
            feed.availableBalance = account.available
            feed.creditLimit = account.limit
            feed.balanceAt = now
        }
    }

    /// Cuentas de los libros que ya reciben los movimientos de una cuenta de un banco **conectado** (salvo `except`). Las de
    /// un banco desconectado quedan libres: al volver a conectar el mismo banco (Plaid le da otro Item), sus cuentas van a
    /// las de antes y no a unas nuevas que repetían todo el año (revisión del 9-dic). Revisión 3: las de un banco que pide
    /// volver a entrar, también, para otro banco de la misma institución (`BankFeedRules.takenAccounts`).
    public func ledgerAccountsTakenByBankFeeds(except feed: BankFeed? = nil) throws -> Set<UUID> {
        BankFeedRules.takenAccounts(feeds: try fetch(BankFeed.self), connections: try bankConnections(), except: feed)
    }

    /// Una cuenta de los libros que parece la misma que esta del banco: del mismo tipo (banco o tarjeta), con los mismos
    /// últimos dígitos o, si no los tiene, el mismo nombre. `nil` = mejor crear una nueva.
    public func suggestedLedgerAccount(for feed: BankFeed) throws -> Account? {
        let subtype: AccountSubtype = feed.isCreditCard ? .creditCard : .bank
        let taken = try ledgerAccountsTakenByBankFeeds(except: feed)
        let candidates = try accounts().filter { $0.subtype == subtype && !taken.contains($0.id) }
        if !feed.mask.isEmpty, let same = candidates.first(where: { $0.last4 == feed.mask }) { return same }
        let name = BankStatementLine.normalized(feed.name)
        return candidates.first { BankStatementLine.normalized($0.name) == name }
    }

    /// Primer día a traer en una cuenta de los libros: el del último movimiento que ya tiene esa cuenta (importado de un
    /// archivo o traído de un banco que se desconectó: antes solo contaban los archivos y, al reconectar, se repetía todo
    /// el año); si no hay ninguno, el 1 de enero de este año. Revisión 3: ese mismo día y no el siguiente, para no perder
    /// lo que el banco asentó ese día después de la última bajada; lo que ya estaba no se repite (`applyPlaidSync` lo
    /// empareja por día e importe). Con `feed`, no cuentan los movimientos que trajo esa misma cuenta del banco: al
    /// volver a elegir su cuenta, «Traer desde» se adelantaba hasta hoy.
    public func suggestedImportStart(for account: Account?, excluding feed: BankFeed? = nil, today: Date = Date(),
                                     calendar: Calendar = .current) throws -> Date {
        let startOfYear = calendar.dateInterval(of: .year, for: today)?.start ?? calendar.startOfDay(for: today)
        guard let account else { return startOfYear }
        guard let last = try lastDayFromOtherSources(account: account, feed: feed) else { return startOfYear }
        return min(calendar.startOfDay(for: last), calendar.startOfDay(for: today))
    }

    /// El día del último movimiento de una cuenta de los libros que no trajo `feed` (con `nil`, el último de todos).
    /// Los que trajo `feed` son los de Plaid que llegaron desde que existe (no se apunta de qué banco vino cada uno).
    func lastDayFromOtherSources(account: Account, feed: BankFeed?) throws -> Date? {
        let accountID: UUID? = account.id
        let plaid = BankSourceKind.plaid.rawValue
        let since = feed?.createdAt ?? .distantFuture
        return try fetch(BankTransaction.self, #Predicate {
            $0.accountID == accountID && ($0.sourceRaw != plaid || $0.importedAt < since)
        }, sortBy: [SortDescriptor(\.date, order: .reverse)], limit: 1).first?.date
    }

    /// Ata una cuenta del banco a una cuenta de los libros (o la deja fuera con `nil`) y elige desde qué día se trae.
    /// Si la cuenta es la misma y «Traer desde» se adelanta, se quita lo que este banco dejó por revisar antes de la fecha
    /// nueva (`droppingBankLines`). Devuelve cuántos movimientos por revisar se quitaron.
    @discardableResult
    public func setBankFeed(_ feed: BankFeed, account: Account?, importFrom: Date, calendar: Calendar = .current) throws -> Int {
        let start = calendar.startOfDay(for: importFrom)
        let advanced = account != nil && feed.accountID == account?.id && start > feed.importFrom
        if let account {
            guard account.subtype.isMoneyAccount, !account.isArchived else {
                throw BookkeepingError.invalidState(String(localized: "Elige una cuenta de banco o tarjeta."))
            }
            if try ledgerAccountsTakenByBankFeeds(except: feed).contains(account.id) {
                throw BookkeepingError.invalidState(String(localized: "Esa cuenta ya recibe los movimientos de otra cuenta del banco."))
            }
        }
        // Revisión 3: el mismo banco conectado otra vez mientras el de antes pide volver a entrar: el nuevo se queda la
        // cuenta y el de antes la suelta (si no, al volver a entrar en él, los dos traerían lo mismo).
        if let account {
            for old in BankFeedRules.releasing(account.id, for: feed, feeds: try fetch(BankFeed.self),
                                               connections: try bankConnections()) {
                old.accountID = nil
                audit("BankFeed", old.id, "map", String(localized: "\(old.displayName): no se trae"))
            }
        }
        feed.accountID = account?.id
        feed.importFrom = start
        audit("BankFeed", feed.id, "map",
              account.map { String(localized: "\(feed.displayName) → \($0.maskedName)") }
                ?? String(localized: "\(feed.displayName): no se trae"))
        var dropped = 0
        if advanced, let account { dropped = try droppingBankLines(before: start, of: feed, in: account) }
        try saveOrRollback()
        return dropped
    }

    /// «Traer desde» adelantado (decisión del usuario, 11-dic): lo que este banco dejó por revisar en la cuenta antes de
    /// la fecha nueva se quita, y también sus «Saltados por repetidos» de esos días (traerlos a «Por revisar» metería
    /// otra vez algo anterior a la fecha). Lo revisado y lo excluido se quedan, igual que lo que vino de un archivo o de
    /// otro banco. Son de este banco los de Plaid llegados desde que existe `feed`, como en `droppingOverlap`. Si después
    /// la fecha vuelve atrás, `BankFeedChoices` pide otra vez el historial y lo quitado vuelve a entrar. Sin guardar: lo
    /// guarda `setBankFeed` junto con la fecha.
    private func droppingBankLines(before start: Date, of feed: BankFeed, in account: Account) throws -> Int {
        let accountID: UUID? = account.id
        let plaid = BankSourceKind.plaid.rawValue
        let toReview = BankTransactionStatus.toReview.rawValue
        let ownSince = feed.createdAt
        let pending = try fetch(BankTransaction.self, #Predicate {
            $0.accountID == accountID && $0.date < start && $0.statusRaw == toReview && $0.sourceRaw == plaid
                && $0.importedAt >= ownSince
        })
        let marks = try fetch(BankTransaction.self, #Predicate {
            $0.accountID == nil && $0.categoryAccountID == accountID && $0.date < start && $0.importedAt >= ownSince
        })
        for bank in pending + marks { context.delete(bank) }
        if !pending.isEmpty {
            audit("BankFeed", feed.id, "dropBefore",
                  String(localized: "\(feed.displayName): \(pending.count) por revisar anteriores al \(AuditFormat.day(start)) quitados al adelantar «Traer desde»"))
        }
        return pending.count
    }

    /// Crea en el plan de cuentas una cuenta para esta del banco («Chase Checking ••4321»): de banco o de tarjeta.
    /// `name`: el que escribió la persona en «Elige las cuentas» (sin él, el del banco).
    public func createLedgerAccount(for feed: BankFeed, name: String? = nil) throws -> Account {
        let subtype: AccountSubtype = feed.isCreditCard ? .creditCard : .bank
        let last4 = feed.mask.count == 4 && feed.mask.allSatisfy(\.isNumber) ? feed.mask : ""
        let account = Account(code: "", name: name ?? (feed.name.isEmpty ? feed.officialName : feed.name), subtype: subtype)
        insert(account)
        do {
            try updateAccount(account, with: AccountInput(code: "", name: account.name, subtype: subtype, last4: last4))
        } catch {
            context.delete(account)
            throw error
        }
        return account
    }

    // MARK: Sincronizar

    /// Escribe lo que trajo una sincronización: saldos, movimientos nuevos, corregidos y quitados. Después hay que
    /// confirmar el turno al servidor; si no se confirma, la siguiente vez llega lo mismo y aquí se salta.
    @discardableResult
    public func applyPlaidSync(_ page: PlaidSyncPage, to connection: BankConnection, calendar: Calendar = .current,
                               now: Date = Date()) throws -> PlaidSyncSummary {
        // Siempre en la empresa del banco, no en la abierta: si se cambiaba de empresa a mitad de una sincronización, lo
        // traído se buscaba en la otra, se saltaba y el servidor lo daba por entregado (revisión del 9-dic).
        if let owner = connection.companyID, owner != companyID {
            return try forCompany(owner).applyPlaidSync(page, to: connection, calendar: calendar, now: now)
        }
        var summary = PlaidSyncSummary()
        try updateFeeds(of: connection, with: page.accounts, now: now)
        let feeds = Dictionary(try bankFeeds(of: connection).map { ($0.plaidAccountID, $0) }, uniquingKeysWith: { first, _ in first })

        // Nuevos, por cuenta de los libros. Lo anterior a «Traer desde» ya está en los libros.
        var lines: [UUID: [BankStatementLine]] = [:]
        for transaction in page.added {
            guard let feed = feeds[transaction.accountID], let accountID = feed.accountID,
                  let line = transaction.statementLine(calendar: calendar), line.date >= feed.importFrom else {
                summary.skipped += 1
                continue
            }
            lines[accountID, default: []].append(line)
        }
        for (accountID, accountLines) in lines.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            guard let account = try account(id: accountID), account.subtype.isMoneyAccount, !account.isArchived else {
                summary.skipped += accountLines.count
                continue
            }
            var accountLines = accountLines
            if let feed = feeds.values.first(where: { $0.accountID == accountID }) {
                accountLines = try droppingOverlap(accountLines, feed: feed, account: account, calendar: calendar, summary: &summary)
            }
            let result = try importStatementLines(accountLines, source: .plaid, into: account)
            summary.added += result.imported.count
            summary.autoApplied += result.autoApplied.count
            summary.duplicates += result.duplicates
            summary.merchantFilled += result.merchantFilled
        }

        // Corregidos o quitados por el banco: solo si siguen por revisar. Lo ya registrado no se toca.
        // Rendimiento (revisión del 9-dic): una búsqueda por página por `externalID` (índice del esquema 9), no una por
        // movimiento que recorría la tabla entera. El estado y el origen se miran aquí, no en la consulta: así SQLite usa
        // el índice de `externalID` y no el del estado (sin estadísticas elige el que fija más columnas).
        var corrections: [(accountID: UUID, externalID: String, line: BankStatementLine)] = []
        for transaction in page.modified {
            guard let feed = feeds[transaction.accountID], let accountID = feed.accountID,
                  let line = transaction.statementLine(calendar: calendar) else { continue }
            corrections.append((accountID, transaction.id, line))
        }
        if !corrections.isEmpty {
            let found = Dictionary(grouping: try bankTransactions(externalIDs: corrections.map(\.externalID)), by: \.externalID)
            for (accountID, externalID, line) in corrections {
                for bank in found[externalID] ?? [] where bank.accountID == accountID && bank.status == .toReview {
                    bank.date = line.date
                    bank.amount = line.amount
                    bank.details = line.details
                    bank.payee = line.payee
                    bank.memo = line.memo
                    bank.merchantLogoURL = line.merchantLogoURL
                    bank.merchantCategory = line.merchantCategory
                    summary.updated += 1
                }
            }
        }
        if !page.removed.isEmpty {
            // Un apunte del traslape no es un movimiento por revisar: lo quita `forgetOverlap`, sin contarlo aquí.
            for bank in try bankTransactions(externalIDs: page.removed)
            where bank.source == .plaid && bank.status == .toReview && !bank.isOverlapMark {
                context.delete(bank)
                summary.removed += 1
            }
        }
        try forgetOverlap(page.removed)

        // Una sincronización que terminó después de desconectar el banco (aquí, en otro aparato o por el servidor) no lo
        // vuelve a dejar conectado.
        if connection.status != .disconnected {
            connection.status = .active
            connection.lastErrorCode = ""
        }
        connection.history = BankHistoryStatus(server: page.history)
        connection.lastSyncAt = now
        if summary.updated + summary.removed > 0 {
            audit("BankConnection", connection.id, "sync",
                  String(localized: "\(connection.institutionName): \(summary.updated) corregidos y \(summary.removed) quitados por el banco"))
        }
        try saveOrRollback()
        return summary
    }

    // MARK: Traslape al reconectar (revisión 3, 9-dic) ─────────────────────────────────────────────────────────────
    //
    // Al volver a conectar el mismo banco, «Traer desde» sugiere el último día que la cuenta ya tenía (de otro banco o de
    // un archivo) para no perder lo que el banco asentó ese día después de la última bajada. Plaid da otros ids al banco
    // nuevo, así que lo de ese día (o de antes, si la persona eligió una fecha anterior) se empareja por día e importe:
    // si otra fuente tiene k movimientos con esa clave, k de este banco no entran. Dos cafés iguales el mismo día y uno
    // ya estaba: entra el otro. Si el banco trae más de k con esa clave, no entran los que más se parecen por nombre a
    // los de la otra fuente (revisión externa del 10-dic: antes eran los primeros, y «Pago» y «Amazon» de $25 el mismo
    // día dejaban fuera «Amazon» y repetían «Pago»). Los saltados quedan apuntados como movimientos sin cuenta, para que el
    // historial que llega en varias vueltas no salte de más ni de menos (`BankTransaction.isOverlapMark`: las pantallas y
    // los recuentos los quitan con `BankTransaction.visible`, y no se revisan, excluyen ni devuelven a la bandeja).
    // Emparejar por día e importe puede saltarse uno que no estaba (la otra fuente tenía «Starbucks» de $5 y el banco
    // solo trae «Uber» de $5 ese día): por eso se ven en «Saltados por repetidos» del banco
    // (`BankFeedRules.overlapSkipped`) y cada uno se puede traer a «Por revisar» (`restoreOverlapSkipped`; revisión
    // externa del 10-dic, 3).
    // Bloque aparte de la búsqueda por `externalID` de `importStatementLines`: solo mira los días del traslape.

    /// `ignoreReason` de los apuntes de lo saltado por traslape (`accountID` vacío; la cuenta, en `categoryAccountID`).
    static let overlapReason = "plaid.traslape"

    private struct OverlapKey: Hashable {
        let day: Date
        let amount: Int64
    }

    /// Las líneas nuevas de Plaid de una cuenta, sin las que ya trajo otra fuente (emparejadas por día e importe hasta el
    /// último día de esa otra fuente). Las que se quitan cuentan como repetidas en `summary`.
    private func droppingOverlap(_ lines: [BankStatementLine], feed: BankFeed, account: Account, calendar: Calendar,
                                 summary: inout PlaidSyncSummary) throws -> [BankStatementLine] {
        guard let lastOther = try lastDayFromOtherSources(account: account, feed: feed).map(calendar.startOfDay(for:)) else {
            return lines
        }
        let overlapping = lines.filter { calendar.startOfDay(for: $0.date) <= lastOther }
        guard let first = overlapping.map({ calendar.startOfDay(for: $0.date) }).min() else { return lines }
        guard let end = calendar.date(byAdding: .day, value: 1, to: lastOther) else { return lines }

        // Lo que ya tiene la cuenta en esos días: de otra fuente (con su clave) o de este banco (por su id).
        let accountID: UUID? = account.id
        let plaid = BankSourceKind.plaid.rawValue
        let ownSince = feed.createdAt
        var others: [OverlapKey: Int] = [:]
        var otherWords: [OverlapKey: [Set<String>]] = [:]
        var ownIDs = Set<String>()
        for bank in try fetch(BankTransaction.self, #Predicate { $0.accountID == accountID && $0.date >= first && $0.date < end }) {
            if bank.sourceRaw == plaid && bank.importedAt >= ownSince {
                ownIDs.insert(bank.externalID)
            } else {
                let key = OverlapKey(day: calendar.startOfDay(for: bank.date), amount: bank.amount)
                others[key, default: 0] += 1
                otherWords[key, default: []].append(Self.overlapWords(bank.details, bank.payee, bank.memo, check: bank.checkNumber))
            }
        }
        // Lo que este mismo banco ya saltó en vueltas anteriores (por id, sin contar dos veces el mismo): sus apuntes son
        // los de esta cuenta desde que existe `feed`, como sus movimientos en `ownIDs`. Los que dejó al reconectar otro
        // banco de antes no cuentan: son líneas de ese banco que nunca entraron en los libros, y lo de la otra fuente
        // (`others`) sigue ahí entero. Cuenta todo apunte suyo, también si la build 82 lo devolvió a la bandeja.
        var skippedIDs = Set<String>()
        var marks: [OverlapKey: [String]] = [:]
        var markRecords: [String: [BankTransaction]] = [:]
        for mark in try fetch(BankTransaction.self, #Predicate {
            $0.accountID == nil && $0.categoryAccountID == accountID && $0.importedAt >= ownSince
        }) {
            markRecords[mark.externalID, default: []].append(mark)
            guard skippedIDs.insert(mark.externalID).inserted else { continue }
            marks[OverlapKey(day: calendar.startOfDay(for: mark.date), amount: mark.amount), default: []].append(mark.externalID)
        }

        // Qué líneas no entran. Por cada clave hay tantos sitios como movimientos de la otra fuente (o como apuntes ya
        // hechos, si son más). Se los quedan los que más palabras comparten con alguno de la otra fuente, compitiendo
        // con lo ya saltado en vueltas anteriores: si ahora llega el que de verdad estaba, lo saltado por error vuelve a
        // entrar (revisión externa del 10-dic, 2: «Amazon» en una vuelta y «Pago» en otra dejaban fuera «Amazon»). A
        // igual parecido, se queda lo ya saltado y después las primeras líneas: sin nombres, como antes.
        var candidates: [OverlapKey: [Int]] = [:]
        var seen = Set<String>()
        for (index, line) in lines.enumerated() {
            let day = calendar.startOfDay(for: line.date)
            guard day <= lastOther, !ownIDs.contains(line.externalID), !skippedIDs.contains(line.externalID),
                  seen.insert(line.externalID).inserted else { continue }
            candidates[OverlapKey(day: day, amount: line.amount), default: []].append(index)
        }
        var toSkip = Set<Int>()
        var toRevive: [String] = []
        for (key, indices) in candidates {
            let markIDs = marks[key, default: []].sorted()
            let slots = max(others[key, default: 0], markIDs.count)
            guard slots > 0 else { continue }
            guard indices.count + markIDs.count > slots else {
                toSkip.formUnion(indices)
                continue
            }
            let words = otherWords[key, default: []]
            func likeness(_ texts: (String, String, String), check: String) -> Int {
                let mine = Self.overlapWords(texts.0, texts.1, texts.2, check: check)
                return words.map { $0.intersection(mine).count }.max() ?? 0
            }
            // De mayor a menor (parecido, 1 si ya estaba saltado, orden al revés).
            var pool: [(rank: (Int, Int, Int), line: Int?, mark: String?)] = []
            for (order, id) in markIDs.enumerated() {
                guard let mark = markRecords[id]?.first else { continue }
                let rank = likeness((mark.details, mark.payee, mark.memo), check: mark.checkNumber)
                pool.append(((rank, 1, -order), nil, id))
            }
            for index in indices {
                let line = lines[index]
                pool.append(((likeness((line.details, line.payee, line.memo), check: line.checkNumber), 0, -index), index, nil))
            }
            pool.sort { $0.rank > $1.rank }
            for (position, entry) in pool.enumerated() {
                if let index = entry.line, position < slots { toSkip.insert(index) }
                if let id = entry.mark, position >= slots { toRevive.append(id) }
            }
        }

        // La empresa, una vez: `insert` la buscaba en cada apunte (dos o tres consultas con todo lo insertado sin
        // guardar), y una vuelta con muchos repetidos crecía con el cuadrado.
        let companyID = try resolvedCompanyID()
        var kept: [BankStatementLine] = []
        for (index, line) in lines.enumerated() {
            let day = calendar.startOfDay(for: line.date)
            guard day <= lastOther, !ownIDs.contains(line.externalID) else {
                kept.append(line)
                continue
            }
            if skippedIDs.contains(line.externalID) {
                summary.duplicates += 1
                continue
            }
            guard toSkip.contains(index) else {
                kept.append(line)
                continue
            }
            skippedIDs.insert(line.externalID)
            let mark = BankTransaction(accountID: nil, date: day, amount: line.amount, details: line.details,
                                       externalID: line.externalID, source: .plaid)
            // Todo lo de la línea, por si en otra vuelta vuelve a entrar (`toRevive`).
            mark.payee = line.payee
            mark.memo = line.memo
            mark.checkNumber = line.checkNumber
            mark.merchantLogoURL = line.merchantLogoURL
            mark.merchantCategory = line.merchantCategory
            mark.status = .ignored
            mark.ignoreReason = Self.overlapReason
            mark.categoryAccountID = account.id
            mark.companyID = companyID
            insert(mark)
            summary.duplicates += 1
        }
        // Lo saltado por error en una vuelta anterior entra ahora como un movimiento más del banco (con sus reglas y su
        // revisión), y su apunte se borra: `importStatementLines` solo busca repetidos en la cuenta, no entre los apuntes.
        for id in toRevive {
            guard let records = markRecords[id], let mark = records.first else { continue }
            kept.append(BankStatementLine(date: mark.date, amount: mark.amount, details: mark.details, payee: mark.payee,
                                          memo: mark.memo, checkNumber: mark.checkNumber, externalID: id,
                                          merchantLogoURL: mark.merchantLogoURL, merchantCategory: mark.merchantCategory))
            records.forEach(context.delete)
        }
        return kept
    }

    /// Las palabras con que se comparan dos movimientos del mismo día e importe en el traslape: en minúsculas y sin
    /// acentos, de tres caracteres o más y sin las que son solo números (las referencias cambian de un banco a otro); el
    /// número de cheque, aparte.
    static func overlapWords(_ texts: String..., check: String) -> Set<String> {
        var words = Set<String>()
        for text in texts {
            let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            for word in folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            where word.count >= 3 && !word.allSatisfy(\.isNumber) {
                words.insert(String(word))
            }
        }
        let check = check.trimmingCharacters(in: .whitespaces)
        if !check.isEmpty { words.insert("#" + check) }
        return words
    }

    /// El banco quitó un movimiento que se había saltado por traslape: deja libre su sitio. Por sus ids (índice del
    /// esquema 9), no todos los apuntes de la empresa.
    private func forgetOverlap(_ removed: [String]) throws {
        guard !removed.isEmpty else { return }
        for mark in try bankTransactions(externalIDs: removed) where mark.isOverlapMark {
            context.delete(mark)
        }
    }

    /// «Traer a Por revisar» un movimiento que se saltó por repetido al volver a conectar el banco: entra en su cuenta
    /// como uno más del banco (con sus reglas y su revisión, como lo que vuelve a entrar en `droppingOverlap`) y se borran
    /// sus apuntes, también la copia de otro aparato. Si la cuenta ya lo tiene, solo se borran los apuntes. Al venir con
    /// la hora de ahora cuenta como de este banco: si el banco lo vuelve a mandar, no se repite. Devuelve el movimiento
    /// que entró.
    @discardableResult
    public func restoreOverlapSkipped(_ mark: BankTransaction) throws -> BankTransaction? {
        guard mark.isOverlapMark, let account = try account(id: mark.categoryAccountID) else {
            throw BookkeepingError.invalidState(String(localized: "Este movimiento ya no está entre los saltados por repetidos."))
        }
        guard !account.isArchived else {
            throw BookkeepingError.invalidState(String(localized: "La cuenta \(account.maskedName) está archivada: desarchívala para traer el movimiento."))
        }
        let accountID: UUID? = account.id
        let line = BankStatementLine(date: mark.date, amount: mark.amount, details: mark.details, payee: mark.payee,
                                     memo: mark.memo, checkNumber: mark.checkNumber, externalID: mark.externalID,
                                     merchantLogoURL: mark.merchantLogoURL, merchantCategory: mark.merchantCategory)
        var changes = Self.bankDetails(mark)
        changes.value(String(localized: "Cuenta"), account.maskedName)
        audit("BankTransaction", mark.id, "restoreOverlap",
              String(localized: "Movimiento saltado por repetido traído a «Por revisar»: \(mark.details)"), changes: changes)
        for copy in try bankTransactions(externalIDs: [mark.externalID])
        where copy.isOverlapMark && copy.categoryAccountID == accountID {
            context.delete(copy)
        }
        // Guarda el borrado, la bitácora y el movimiento nuevo juntos; si falla, `saveOrRollback` lo deshace todo.
        return try importStatementLines([line], source: .plaid, into: account).imported.first
    }

    // ── Fin del traslape al reconectar ─────────────────────────────────────────────────────────────────────────────

    // MARK: Saldo inicial según el banco

    /// 1.5, alta con «Conectar mi banco al terminar» (canvas, página 5.6): el saldo de apertura de cada cuenta de los
    /// libros que recibe una de este banco, sacado de lo que dice el banco. En «Traer desde», el saldo de hoy según el
    /// banco menos todo lo traído desde ese día: así, con «Por revisar» registrado, los libros dicen lo mismo que el
    /// banco. Un asiento de apertura por cuenta (`EntrySource.opening`, contra 3900 · Saldos de apertura) con la fecha de
    /// su «Traer desde». Se salta las cuentas sin saldo del banco, las que ya tienen saldo de apertura y las que dan cero.
    /// Hay que llamarlo con el historial completo: si no, falta lo más antiguo y el saldo saldría mal.
    @discardableResult
    public func recordOpeningBalancesFromBank(_ connection: BankConnection) throws -> [JournalEntry] {
        let equity = try systemAccount(.openingBalanceEquity)
        let opening = EntrySource.opening.rawValue
        let posted = EntryStatus.posted.rawValue
        let openingEntries = try fetch(JournalEntry.self, #Predicate { $0.sourceRaw == opening && $0.statusRaw == posted })
        let alreadyOpened = Set(openingEntries.flatMap { ($0.lines ?? []).compactMap { $0.account?.id } })
        var entries: [JournalEntry] = []
        for feed in try bankFeeds(of: connection) {
            guard let accountID = feed.accountID, let current = feed.currentBalance, !alreadyOpened.contains(accountID),
                  let account = try account(id: accountID), account.subtype.isMoneyAccount, !account.isArchived else { continue }
            let since = feed.importFrom
            let bookAccountID: UUID? = accountID
            let moved = try fetch(BankTransaction.self, #Predicate { $0.accountID == bookAccountID && $0.date >= since })
                .reduce(Int64(0)) { $0 + $1.amount }
            // Con el signo de los libros (debe − haber): lo que se debe en una tarjeta es negativo.
            let today = feed.isCreditCard ? -current : current
            let balance = today - moved
            guard balance != 0 else { continue }
            let lines: [JournalLineDraft] = balance > 0
                ? [.debit(account.id, balance), .credit(equity.id, balance)]
                : [.debit(equity.id, -balance), .credit(account.id, -balance)]
            let memo = String(localized: "Saldo inicial según \(connection.institutionName)")
            entries.append(try post(JournalEntryDraft(date: since, memo: memo, source: .opening, lines: lines), save: false))
        }
        if !entries.isEmpty { try saveOrRollback() }
        return entries
    }

    /// Pone al día lo que dice el servidor de un banco: estado, error y cómo va el historial.
    public func updateBankConnection(_ connection: BankConnection, from info: PlaidConnectionInfo) throws {
        connection.status = BankConnectionStatus(server: info.status)
        connection.lastErrorCode = info.error ?? ""
        connection.history = BankHistoryStatus(server: info.history)
        if let syncedAt = info.syncedAt { connection.lastSyncAt = max(connection.lastSyncAt ?? syncedAt, syncedAt) }
        try saveOrRollback()
    }

    /// El banco pide volver a entrar (o dio otro error): se apunta para enseñarlo.
    public func markBankConnection(_ connection: BankConnection, status: BankConnectionStatus, errorCode: String = "") throws {
        connection.status = status
        connection.lastErrorCode = errorCode
        try saveOrRollback()
    }

    /// Desconectado (aquí o en otro aparato): deja de traer. Las cuentas siguen atadas para que se vea de dónde vino
    /// cada movimiento; lo traído se queda en los libros.
    public func disconnectBankConnection(_ connection: BankConnection) throws {
        guard connection.status != .disconnected else { return }
        connection.status = .disconnected
        audit("BankConnection", connection.id, "disconnect", String(localized: "Banco desconectado: \(connection.institutionName)"))
        try saveOrRollback()
    }

    /// Movimientos de Plaid repetidos en la misma cuenta (dos aparatos sincronizaron a la vez y iCloud los juntó): se
    /// queda el que ya se revisó o, si ninguno, el más antiguo. Solo se borran repetidos que siguen por revisar.
    /// `accounts`: solo en esas cuentas de los libros (las que acaba de sincronizar `BankFeedSync`); sin ellas, en todas.
    /// Rendimiento (revisión del 9-dic): antes leía todos los movimientos de Plaid de la empresa tras cada sincronización.
    /// Con `accounts`, solo los grupos que pueden perder alguno: los `externalID` de lo que sigue por revisar en esas
    /// cuentas, y de esos todos los suyos (índices del esquema 9). Un grupo sin nada por revisar no cambia, así que da lo
    /// mismo que mirarlo todo.
    @discardableResult
    public func removeDuplicatePlaidTransactions(accounts: Set<UUID>? = nil) throws -> Int {
        let plaid = BankSourceKind.plaid.rawValue
        var all: [BankTransaction] = []
        if let accounts {
            let toReview = BankTransactionStatus.toReview.rawValue
            for accountID in accounts.sorted(by: { $0.uuidString < $1.uuidString }) {
                let id: UUID? = accountID
                let pending = try fetch(BankTransaction.self, #Predicate { $0.accountID == id && $0.statusRaw == toReview && $0.sourceRaw == plaid })
                guard !pending.isEmpty else { continue }
                all += try bankTransactions(in: accountID, externalIDs: pending.map(\.externalID)).filter { $0.source == .plaid }
            }
            // El orden de antes (`importedAt` y después `id`, como lo ordena SQLite: los bytes del UUID, igual que su texto).
            all.sort { ($0.importedAt, $0.id.uuidString) < ($1.importedAt, $1.id.uuidString) }
        } else {
            all = try fetch(BankTransaction.self, #Predicate { $0.sourceRaw == plaid },
                            sortBy: [SortDescriptor(\.importedAt), SortDescriptor(\.id)])
        }
        var groups: [String: [BankTransaction]] = [:]
        for bank in all { groups["\(bank.accountID?.uuidString ?? "")|\(bank.externalID)", default: []].append(bank) }
        var removed = 0
        for group in groups.values where group.count > 1 {
            let keep = group.first { $0.status != .toReview } ?? group[0]
            for bank in group where bank !== keep && bank.status == .toReview {
                context.delete(bank)
                removed += 1
            }
        }
        if removed > 0 { try saveOrRollback() }
        return removed
    }

    /// Cuántos movimientos de este banco no tienen logo ni categoría del comercio: los traídos antes del esquema 8 (1.5,
    /// build 81). Volviendo a traer el historial (`reiniciar`), `importStatementLines` se los pone.
    public func plaidTransactionsLackingMerchantInfo(of connection: BankConnection) throws -> Int {
        let accounts = Set(try bankFeeds(of: connection).compactMap(\.accountID))
        guard !accounts.isEmpty else { return 0 }
        let plaid = BankSourceKind.plaid.rawValue
        // Un recuento por cuenta (índice cuenta + fecha), sin leer los movimientos.
        return try accounts.reduce(0) { total, accountID in
            let id: UUID? = accountID
            return total + (try count(BankTransaction.self, #Predicate {
                $0.accountID == id && $0.sourceRaw == plaid && $0.merchantLogoURL == "" && $0.merchantCategory == ""
            }))
        }
    }
}

extension BankTransaction {
    /// Sin logo ni categoría del comercio (de un archivo, o de Plaid antes del esquema 8).
    public var lacksMerchantInfo: Bool { merchantLogoURL.isEmpty && merchantCategory.isEmpty }
}

extension BankFeed {
    /// «Chase Checking ••4321».
    public var displayName: String {
        let name = name.isEmpty ? officialName : name
        return mask.isEmpty ? name : "\(name) ••\(mask)"
    }
}
