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

    /// La cuenta del banco que trae movimientos a esta cuenta de los libros, si hay.
    public func bankFeed(for account: Account) throws -> BankFeed? {
        let accountID: UUID? = account.id
        let feeds = try fetch(BankFeed.self, #Predicate { $0.accountID == accountID })
        let active = try Set(bankConnections().map(\.id))
        return feeds.first { feed in feed.connectionID.map(active.contains) ?? false }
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

    /// Una cuenta de los libros que parece la misma que esta del banco: del mismo tipo (banco o tarjeta), con los mismos
    /// últimos dígitos o, si no los tiene, el mismo nombre. `nil` = mejor crear una nueva.
    public func suggestedLedgerAccount(for feed: BankFeed) throws -> Account? {
        let subtype: AccountSubtype = feed.isCreditCard ? .creditCard : .bank
        let taken = Set(try fetch(BankFeed.self).filter { $0.id != feed.id }.compactMap(\.accountID))
        let candidates = try accounts().filter { $0.subtype == subtype && !taken.contains($0.id) }
        if !feed.mask.isEmpty, let same = candidates.first(where: { $0.last4 == feed.mask }) { return same }
        let name = BankStatementLine.normalized(feed.name)
        return candidates.first { BankStatementLine.normalized($0.name) == name }
    }

    /// Primer día a traer en una cuenta de los libros: el siguiente al último movimiento importado a mano (CSV u OFX) de
    /// esa cuenta, para no repetirlo; si no hay ninguno, el 1 de enero de este año.
    public func suggestedImportStart(for account: Account?, today: Date = Date(), calendar: Calendar = .current) throws -> Date {
        let startOfYear = calendar.dateInterval(of: .year, for: today)?.start ?? calendar.startOfDay(for: today)
        guard let account else { return startOfYear }
        let plaid = BankSourceKind.plaid.rawValue
        let accountID: UUID? = account.id
        let last = try fetch(BankTransaction.self, #Predicate { $0.accountID == accountID && $0.sourceRaw != plaid },
                             sortBy: [SortDescriptor(\.date, order: .reverse)], limit: 1).first
        guard let last, let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last.date)) else {
            return startOfYear
        }
        return min(next, calendar.startOfDay(for: today))
    }

    /// Ata una cuenta del banco a una cuenta de los libros (o la deja fuera con `nil`) y elige desde qué día se trae.
    public func setBankFeed(_ feed: BankFeed, account: Account?, importFrom: Date, calendar: Calendar = .current) throws {
        if let account {
            guard account.subtype.isMoneyAccount, !account.isArchived else {
                throw BookkeepingError.invalidState(String(localized: "Elige una cuenta de banco o tarjeta."))
            }
            let accountID: UUID? = account.id
            let feedID = feed.id
            if try !fetch(BankFeed.self, #Predicate { $0.accountID == accountID && $0.id != feedID }).isEmpty {
                throw BookkeepingError.invalidState(String(localized: "Esa cuenta ya recibe los movimientos de otra cuenta del banco."))
            }
        }
        feed.accountID = account?.id
        feed.importFrom = calendar.startOfDay(for: importFrom)
        audit("BankFeed", feed.id, "map",
              account.map { String(localized: "\(feed.displayName) → \($0.maskedName)") }
                ?? String(localized: "\(feed.displayName): no se trae"))
        try saveOrRollback()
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
            let result = try importStatementLines(accountLines, source: .plaid, into: account)
            summary.added += result.imported.count
            summary.autoApplied += result.autoApplied.count
            summary.duplicates += result.duplicates
            summary.merchantFilled += result.merchantFilled
        }

        // Corregidos o quitados por el banco: solo si siguen por revisar. Lo ya registrado no se toca.
        let toReview = BankTransactionStatus.toReview.rawValue
        let plaid = BankSourceKind.plaid.rawValue
        for transaction in page.modified {
            guard let feed = feeds[transaction.accountID], let accountID = feed.accountID,
                  let line = transaction.statementLine(calendar: calendar) else { continue }
            let externalID = transaction.id
            let existing = try fetch(BankTransaction.self, #Predicate {
                $0.accountID == accountID && $0.externalID == externalID && $0.statusRaw == toReview
            })
            for bank in existing {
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
        for externalID in page.removed {
            let existing = try fetch(BankTransaction.self, #Predicate {
                $0.externalID == externalID && $0.sourceRaw == plaid && $0.statusRaw == toReview
            })
            for bank in existing {
                context.delete(bank)
                summary.removed += 1
            }
        }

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
    @discardableResult
    public func removeDuplicatePlaidTransactions() throws -> Int {
        let plaid = BankSourceKind.plaid.rawValue
        let all = try fetch(BankTransaction.self, #Predicate { $0.sourceRaw == plaid },
                            sortBy: [SortDescriptor(\.importedAt), SortDescriptor(\.id)])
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
        return try fetch(BankTransaction.self, #Predicate { $0.sourceRaw == plaid && $0.merchantLogoURL == "" && $0.merchantCategory == "" })
            .count { $0.accountID.map(accounts.contains) ?? false }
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
