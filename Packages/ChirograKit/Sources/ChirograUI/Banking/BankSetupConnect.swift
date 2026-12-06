import ChirograData
import Foundation
import Observation

// MARK: - Alta con «Conectar mi banco al terminar» (canvas «Chirogra — 1.5», página 5.6)
//
// Con el interruptor encendido, el alta no pide el saldo del banco: crea la empresa y la app abre «Conectar banco» en
// cuanto se ve. Cuando llega todo el historial de ese banco, el saldo inicial de cada cuenta atada es el de hoy según el
// banco menos lo traído desde «Traer desde» (`Bookkeeper.recordOpeningBalancesFromBank`). La empresa queda apuntada en
// este aparato hasta entonces: si la persona cierra «Conectar banco» sin terminar, el saldo sale del primer banco que
// conecte después en esa empresa (salvo en las cuentas que ya tengan saldo de apertura, puesto a mano).

@MainActor
@Observable
final class BankSetupConnect {
    static let shared = BankSetupConnect()

    /// La raíz abre «Conectar banco» en cuanto se ve la app (lo pide el alta al terminar).
    var requested = false
    /// Al cerrarse «Conectar banco», empezar el tutorial de seguir (alta de la primera empresa propia).
    var startsTutorialAfter = false

    private static let pendingKey = "banca.saldoInicialDelBanco"

    /// Empresas de este aparato cuyo saldo inicial sale del banco.
    private static var pending: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: pendingKey) ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: pendingKey) }
    }

    /// Lo pide el alta: el saldo de esta empresa saldrá del banco y, al verse la app, se abre «Conectar banco».
    func request(company: UUID, tutorialAfter: Bool) {
        Self.pending.insert(company.uuidString)
        startsTutorialAfter = tutorialAfter
        requested = true
    }

    /// Después de cada sincronización: con el historial completo y alguna cuenta del banco atada a los libros, pone el
    /// saldo inicial de esa empresa y la deja de esperar.
    static func applyIfPending(_ connection: BankConnection, books: Bookkeeper) {
        guard connection.history == .complete, let companyID = connection.companyID,
              pending.contains(companyID.uuidString) else { return }
        let scoped = books.forCompany(companyID)
        guard let feeds = try? scoped.bankFeeds(of: connection), feeds.contains(where: { $0.accountID != nil }) else { return }
        do {
            try scoped.recordOpeningBalancesFromBank(connection)
            pending.remove(companyID.uuidString)
        } catch {
            // Se vuelve a intentar con la siguiente sincronización.
        }
    }
}
