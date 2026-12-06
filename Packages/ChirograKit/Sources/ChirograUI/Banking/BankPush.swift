import ChirograData
import Foundation
import SwiftData
import UserNotifications
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Avisos push de los bancos (canvas «Chirogra — 1.5», página 5.5)
//
// El servidor manda dos clases de aviso a los aparatos con sesión de Chirogra (`servidor/…/banco/avisos.ts`):
// - «Ribera Bank pide volver a entrar»: se ve tal cual; al tocarlo, «Bancos conectados» de esa empresa.
// - Silencioso, «hay movimientos nuevos»: la app despierta, los trae y, si no está a la vista, avisa ella misma
//   «Llegaron 38 movimientos de Ribera Bank a «Por revisar»» (como mucho una vez al día por banco).
// Sin la llave de APNs en el servidor no llega nada y todo sigue como antes (el resumen diario de la 1.4 avisa igual).

@MainActor
public enum BankPush {
    /// Los libros, para traer lo nuevo al despertar con un aviso silencioso (lo pone la raíz al abrir).
    static var container: ModelContainer?
    private static let tokenKey = "banca.aparato.token"

    /// Pide el token de APNs. Solo con sesión de Chirogra: sin banco no hacen falta avisos.
    static func start() {
        guard ChirograAccount.shared.isSignedIn else { return }
        #if os(iOS)
        UIApplication.shared.registerForRemoteNotifications()
        #elseif os(macOS)
        NSApplication.shared.registerForRemoteNotifications()
        #endif
    }

    /// El sistema dio el token de este aparato: se guarda y, con sesión, se manda al servidor.
    public static func registered(deviceToken: Data) {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        UserDefaults.standard.set(token, forKey: tokenKey)
        Task { await sendToken() }
    }

    /// Manda el token al servidor (también al iniciar sesión, si ya se tenía).
    static func sendToken() async {
        guard ChirograAccount.shared.isSignedIn, let token = UserDefaults.standard.string(forKey: tokenKey) else { return }
        let english = Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true
        #if os(macOS)
        let platform = "macos"
        #else
        let platform = "ios"
        #endif
        try? await BankServer.registerDevice(token: token, sandbox: usesSandboxAPNs, platform: platform,
                                             language: english ? "en" : "es")
    }

    /// Antes de cerrar sesión: este aparato deja de recibir los avisos de esa cuenta.
    static func forget() async {
        guard let token = UserDefaults.standard.string(forKey: tokenKey) else { return }
        try? await BankServer.forgetDevice(token: token)
    }

    /// Un aviso push que llegó a la app. Con el de «hay movimientos nuevos», trae lo de ese banco y avisa si llegó algo
    /// con la app fuera de la vista. Devuelve si trajo algo.
    public static func handle(_ userInfo: [AnyHashable: Any]) async -> Bool {
        guard userInfo["chirogra"] as? String == "banco-movimientos", let serverID = userInfo["conexion"] as? String,
              let container else { return false }
        let context = container.mainContext
        let descriptor = FetchDescriptor<BankConnection>(predicate: #Predicate { $0.serverID == serverID })
        guard let connection = (try? context.fetch(descriptor))?.first, connection.status != .disconnected else { return false }
        let base = Bookkeeper(context: context)
        let books = connection.companyID.map { base.forCompany($0) } ?? base
        guard let summary = await BankFeedSync.shared.sync(connection, books: books), summary.added > 0 else { return false }
        await BankFeedSync.notifyArrived(summary.added, connection: connection, books: books)
        return true
    }

    /// Pide permiso para avisar (la primera vez que se conecta un banco: «Trayendo… te avisamos cuando lleguen»).
    static func askPermission() {
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) }
    }

    /// El entorno de APNs de esta copia: `development` en las instaladas desde Xcode, `production` en TestFlight y la
    /// App Store (que no llevan el perfil de desarrollo dentro, o lo llevan con `production`).
    private static let usesSandboxAPNs: Bool = {
        #if os(macOS)
        let url = Bundle.main.bundleURL.appending(path: "Contents/embedded.provisionprofile")
        #else
        let url = Bundle.main.bundleURL.appending(path: "embedded.mobileprovision")
        #endif
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .isoLatin1),
              let key = text.range(of: "aps-environment</key>") else { return false }
        let rest = text[key.upperBound...].prefix(80)
        return rest.contains("development")
    }()
}
