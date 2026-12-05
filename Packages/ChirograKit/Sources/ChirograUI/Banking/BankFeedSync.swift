import ChirograCore
import ChirograData
import Foundation
import SwiftData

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
    @ObservationIgnored private var lastAutomatic: Date?

    /// La sincronización automática (al abrir Banca o volver a la app) se hace como mucho cada 15 minutos.
    static let automaticInterval: TimeInterval = 15 * 60

    /// El usuario con el que este aparato habla con el servidor (`""` en las pruebas sin sesión).
    var currentOwner: String { ChirograAccount.shared.session?.userID ?? (BankServer.testSecret != nil ? "" : "-") }

    /// Si este aparato puede traer los movimientos de este banco: mismo ambiente y misma cuenta de Chirogra que lo
    /// conectó. Uno conectado con otra cuenta se deja como está.
    func isMine(_ connection: BankConnection) -> Bool {
        connection.environment == BankServer.environment.rawValue && connection.ownerID == currentOwner
    }

    /// Trae lo nuevo de todos los bancos conectados de la empresa abierta.
    func syncAll(context: ModelContext, automatic: Bool = false) async {
        if automatic, let lastAutomatic, Date().timeIntervalSince(lastAutomatic) < Self.automaticInterval { return }
        let books = Bookkeeper(context: context)
        guard let connections = try? books.bankConnections().filter(isMine), !connections.isEmpty else { return }
        lastAutomatic = Date()
        await refreshStatuses(books: books)
        for connection in connections where connection.status == .active {
            await sync(connection, books: books)
        }
        _ = try? books.removeDuplicatePlaidTransactions()
    }

    /// Trae lo nuevo de un banco y lo escribe en los libros.
    @discardableResult
    func sync(_ connection: BankConnection, books: Bookkeeper) async -> PlaidSyncSummary? {
        let id = connection.serverID
        guard isMine(connection), !syncing.contains(id) else { return nil }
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
        } catch {
            problems[id] = .server
        }
        return nil
    }

    /// Lo que dice el servidor de cada banco de esta cuenta: estado y cómo va el historial. Los que el servidor ya no
    /// tiene se desconectaron desde otro aparato.
    func refreshStatuses(books: Bookkeeper) async {
        guard let infos = try? await BankServer.connections() else { return }
        let byID = Dictionary(infos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for connection in (try? books.bankConnections()) ?? [] where isMine(connection) {
            if let info = byID[connection.serverID] {
                try? books.updateBankConnection(connection, from: info)
            } else {
                try? books.disconnectBankConnection(connection)
            }
        }
    }

    /// Desconecta un banco en el servidor (y en Plaid) y en los libros. Lo traído se queda. Uno conectado con otra
    /// cuenta de Chirogra no se puede desconectar desde aquí: en los libros dejaría de verse, pero Plaid lo seguiría
    /// cobrando.
    func disconnect(_ connection: BankConnection, books: Bookkeeper) async throws {
        guard isMine(connection) else { throw BankServerError.notSignedIn }
        do {
            try await BankServer.disconnect(serverID: connection.serverID)
        } catch BankServerError.notFound {
            // Ya no estaba.
        }
        try books.disconnectBankConnection(connection)
        problems[connection.serverID] = nil
    }
}
