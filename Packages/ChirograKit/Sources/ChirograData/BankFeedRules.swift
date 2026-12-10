import ChirograCore
import Foundation

// MARK: - Qué banco trae cada cuenta de los libros (revisión 3, 9-dic)
//
// Al volver a conectar el mismo banco, una cuenta de los libros queda con dos cuentas del banco: la del banco
// desconectado y la del nuevo. Las pantallas tomaban la primera (la vieja) y veían la cuenta «Desconectada». Estas reglas
// son puras (listas que ya tiene la vista, sin leer los libros) para que todas las pantallas y los libros elijan igual.

public enum BankFeedRules {

    /// La cuenta del banco que trae los movimientos a esta cuenta de los libros: la de un banco conectado (antes uno que
    /// trae que uno que pide volver a entrar); si ninguno lo está, la más reciente (para el «Desconectada» por falta de
    /// plan). `connections` puede traer también los desconectados.
    public static func feed(for accountID: UUID?, feeds: [BankFeed], connections: [BankConnection]) -> BankFeed? {
        guard let accountID else { return nil }
        let candidates = feeds.filter { $0.accountID == accountID }
        guard candidates.count > 1 else { return candidates.first }
        let byID = Dictionary(connections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func rank(_ feed: BankFeed) -> Int {
            switch feed.connectionID.flatMap({ byID[$0] })?.status {
            case .active: 0
            case .needsLogin: 1
            default: 2
            }
        }
        return candidates.min { a, b in
            let (ra, rb) = (rank(a), rank(b))
            return ra != rb ? ra < rb : a.createdAt > b.createdAt
        }
    }

    /// Cuentas de los libros que ya reciben los movimientos de una cuenta de un banco **conectado**, salvo `except`.
    /// Las de un banco desconectado quedan libres. Las de un banco que pide volver a entrar también, pero solo para otro
    /// banco de la misma institución: es el caso de conectar otra vez el mismo banco en vez de «Volver a entrar»
    /// (`releasing` dice cuáles suelta al atarse).
    public static func takenAccounts(feeds: [BankFeed], connections: [BankConnection], except feed: BankFeed? = nil) -> Set<UUID> {
        let live = Dictionary(connections.filter { $0.status != .disconnected }.map { ($0.id, $0) },
                              uniquingKeysWith: { first, _ in first })
        let mine = feed?.connectionID.flatMap { id in connections.first { $0.id == id } }
        return Set(feeds.compactMap { other -> UUID? in
            guard other.id != feed?.id, let connection = other.connectionID.flatMap({ live[$0] }) else { return nil }
            if let mine, replaces(mine, connection) { return nil }
            return other.accountID
        })
    }

    /// Cuentas de un banco que pide volver a entrar que este banco nuevo de la misma institución deja sin cuenta al
    /// atarse a `accountID`: si no, al volver a entrar en el viejo, los dos traerían lo mismo.
    public static func releasing(_ accountID: UUID, for feed: BankFeed, feeds: [BankFeed], connections: [BankConnection]) -> [BankFeed] {
        guard let mine = feed.connectionID.flatMap({ id in connections.first { $0.id == id } }) else { return [] }
        return feeds.filter { other in
            guard other.id != feed.id, other.accountID == accountID,
                  let connection = other.connectionID.flatMap({ id in connections.first { $0.id == id } }) else { return false }
            return replaces(mine, connection)
        }
    }

    /// `new` es otra conexión de la misma institución que `old`, y `old` pide volver a entrar.
    static func replaces(_ new: BankConnection, _ old: BankConnection) -> Bool {
        new.id != old.id && new.status != .disconnected && old.status == .needsLogin && sameInstitution(new.institutionName, old.institutionName)
    }

    public static func sameInstitution(_ a: String, _ b: String) -> Bool {
        let a = BankStatementLine.normalized(a), b = BankStatementLine.normalized(b)
        return !a.isEmpty && a == b
    }

    /// Conectar otra vez un banco que ya está: una conexión viva de la misma institución con alguna cuenta de los mismos
    /// últimos dígitos que las que acaba de compartir (Plaid recomienda mirarlo antes de canjear el `public_token`). Si
    /// el banco no da los dígitos, basta la institución. La que pide volver a entrar va primero.
    public static func existingConnection(institution: String, masks: [String], connections: [BankConnection],
                                          feeds: [BankFeed]) -> BankConnection? {
        let shared = Set(masks.filter { !$0.isEmpty })
        let same = connections.filter { $0.status != .disconnected && sameInstitution($0.institutionName, institution) }
            .filter { connection in
                let known = Set(feeds.filter { $0.connectionID == connection.id }.map(\.mask).filter { !$0.isEmpty })
                return shared.isEmpty || known.isEmpty || !shared.isDisjoint(with: known)
            }
        return same.first { $0.status == .needsLogin } ?? same.first
    }

    /// Movimientos que trajo un banco a sus cuentas de los libros. Si una cuenta recibió antes de otro banco (el mismo
    /// banco, desconectado y vuelto a conectar), solo cuentan los que llegaron mientras era de este: desde que se conectó
    /// y hasta que se conectó el siguiente que la trae. `transactions`: los de Plaid.
    public static func broughtCount(of connection: BankConnection, feeds: [BankFeed], connections: [BankConnection],
                                    transactions: [BankTransaction]) -> Int {
        let connectedAt = Dictionary(connections.map { ($0.id, $0.connectedAt) }, uniquingKeysWith: { first, _ in first })
        var count = 0
        for feed in feeds where feed.connectionID == connection.id {
            guard let accountID = feed.accountID else { continue }
            let start = connection.connectedAt
            // El siguiente banco que trae a esta cuenta, si lo hay.
            let end = feeds.filter { $0.accountID == accountID && $0.connectionID != connection.id }
                .compactMap { $0.connectionID.flatMap { connectedAt[$0] } }
                .filter { $0 > start }
                .min()
            count += transactions.count { bank in
                bank.accountID == accountID && bank.source == .plaid && bank.importedAt >= start
                    && end.map { bank.importedAt < $0 } ?? true
            }
        }
        return count
    }

    /// Lo que este banco se saltó por repetido al volver a conectarlo (`BankTransaction.isOverlapMark`): los apuntes de
    /// sus cuentas de los libros hechos mientras eran suyas (el mismo reparto que `broughtCount`), uno por movimiento del
    /// banco (dos aparatos pueden haber hecho el mismo) y del más reciente al más antiguo. `marks`: los movimientos sin
    /// cuenta. Revisión externa del 10-dic (3): antes no se veían en ninguna parte.
    public static func overlapSkipped(of connection: BankConnection, feeds: [BankFeed], connections: [BankConnection],
                                      marks: [BankTransaction]) -> [BankTransaction] {
        let connectedAt = Dictionary(connections.map { ($0.id, $0.connectedAt) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var found: [BankTransaction] = []
        for feed in feeds where feed.connectionID == connection.id {
            guard let accountID = feed.accountID else { continue }
            let start = connection.connectedAt
            let end = feeds.filter { $0.accountID == accountID && $0.connectionID != connection.id }
                .compactMap { $0.connectionID.flatMap { connectedAt[$0] } }
                .filter { $0 > start }
                .min()
            for mark in marks where mark.isOverlapMark && mark.categoryAccountID == accountID && mark.importedAt >= start
                && end.map({ mark.importedAt < $0 }) ?? true {
                if seen.insert("\(accountID.uuidString)|\(mark.externalID)").inserted { found.append(mark) }
            }
        }
        return found.sorted { $0.date != $1.date ? $0.date > $1.date : $0.importedAt < $1.importedAt }
    }
}
