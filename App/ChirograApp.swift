import ChirograCore
import ChirograData
import ChirograUI
import SwiftData
import SwiftUI

@main
struct ChirograApp: App {
    /// Contenedor de iCloud (capacidad de iCloud con CloudKit en `App/Chirogra.entitlements`).
    static let cloudKitContainer = "iCloud.com.chirogra.app"

    @State private var books: BooksStore
    #if os(macOS)
    @NSApplicationDelegateAdaptor(ChirograAppDelegate.self) private var appDelegate
    #else
    @UIApplicationDelegateAdaptor(ChirograPhoneDelegate.self) private var phoneDelegate
    #endif

    init() {
        #if DEBUG
        // `-qa.esquemaCloudKit 1` (solo Debug, en un aparato con sesión de iCloud): crea el esquema de CloudKit en
        // desarrollo y anota el resultado en el registro y en `qa.esquemaCloudKit.resultado` de los ajustes.
        if UserDefaults.standard.bool(forKey: "qa.esquemaCloudKit") {
            let result: String
            do {
                try ChirograStore.initializeCloudKitSchema(containerIdentifier: Self.cloudKitContainer)
                result = "listo"
            } catch {
                result = "error \(error)"
            }
            NSLog("Chirogra esquema CloudKit: %@", result)
            // También en los ajustes de la app, para leerlo con `defaults read` (el registro no siempre se ve).
            UserDefaults.standard.set("\(Date.now.formatted(.iso8601)) \(result)", forKey: "qa.esquemaCloudKit.resultado")
            // Sale sin abrir los libros: esta compilación lleva un esquema nuevo y migraría el almacén del aparato, que la
            // versión instalada ya no podría abrir (1.2, 10-nov).
            exit(0)
        }
        #endif
        // Pistas de una sola vez (TipKit; en Debug, `-qa.pistas reset|todas|ocultas`).
        ChirograTips.configure()
        // Abre los libros; si no se puede, la pantalla de recuperación en vez de cerrar la app (`StoreRecoveryView`).
        let books = BooksStore()
        _books = State(initialValue: books)
        #if DEBUG
        // `-qa.reiniciar 1` (solo Debug; pruebas de interfaz, `UITests/`): borra los libros al abrir, para que cada prueba
        // empiece igual. Con `-qa.muestra 1` vuelven a cargarse los datos de ejemplo.
        if let container = books.container, UserDefaults.standard.bool(forKey: "qa.reiniciar") {
            try? BackupArchive.eraseAll(in: container.mainContext)
        }
        // `-qa.vacia 1` (solo Debug): una empresa nueva y vacía, sin pasar por el alta (estados vacíos y pistas).
        if let container = books.container, UserDefaults.standard.bool(forKey: "qa.vacia") {
            let books = Bookkeeper(context: container.mainContext, actor: "QA")
            if (try? books.company()) == nil {
                try? books.setUpCompany(legalName: "Taller Luna LLC", displayName: "Taller Luna", entityType: .llc, state: "TX")
            }
        }
        // `-qa.prueba12 1` (solo Debug): empresa «Prueba 1.2» con todo lo de la 1.2, para probar iCloud en Producción.
        if let container = books.container, UserDefaults.standard.bool(forKey: "qa.prueba12") { QAVersion12.makeTestCompany(in: container.mainContext) }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            if let container = books.container {
                ChirograRootView()
                    .modelContainer(container)
            } else {
                StoreRecoveryView(errorText: books.errorText, retry: books.open, setAside: books.setAsideAndOpen)
            }
        }
        .commands { ChirograHelpCommands() }
        #if os(macOS)
        .defaultSize(width: 1280, height: 820)
        #endif
    }
}

/// Los libros de la app: el `ModelContainer` o, si no se pudo abrir ni con iCloud ni en local, el error para la
/// pantalla de recuperación (antes, `fatalError`: la app se cerraba al abrir, cada vez; revisión externa del 21-nov).
@MainActor
@Observable
final class BooksStore {
    private(set) var container: ModelContainer?
    private(set) var errorText = ""

    init() { open() }

    func open() {
        do {
            container = try Self.makeContainer()
            errorText = ""
        } catch {
            container = nil
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
            errorText = "Chirogra \(version) (\(build)) · \(Date.now.formatted(.iso8601))\n\(error)"
            NSLog("Chirogra no pudo abrir la base de datos: %@", "\(error)")
        }
    }

    /// Aparta la base que no se abre y abre una nueva (`ChirograStore.setAsideStore`).
    func setAsideAndOpen() throws -> URL {
        let folder = try ChirograStore.setAsideStore()
        NSLog("Chirogra apartó la base de datos en %@", folder.path(percentEncoded: false))
        open()
        return folder
    }

    private static func makeContainer() throws -> ModelContainer {
        #if DEBUG
        // `-qa.baseRota 1` (solo Debug): la pantalla de recuperación sin estropear nada.
        if UserDefaults.standard.bool(forKey: "qa.baseRota") {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "Prueba de la pantalla de recuperación (-qa.baseRota)"])
        }
        #endif
        // iCloud encendido en los aparatos nuevos; los que ya tenían libros locales siguen como estaban.
        let wantsSync = ChirograStore.resolveSyncPreference()
        do {
            let container = try ChirograStore.makeContainer(cloudKitContainer: wantsSync ? ChirograApp.cloudKitContainer : nil)
            // Empresas borradas en cualquier aparato (`DeletedCompanies`, almacén de clave-valor de iCloud): solo con iCloud.
            DeletedCompanies.isEnabled = wantsSync
            if wantsSync {
                NSUbiquitousKeyValueStore.default.synchronize()
                // Antes de dibujar nada: lo que un aparato atrasado volvió a subir de una empresa borrada no llega a verse.
                _ = try? DeletedCompanies.sweep(in: container.mainContext)
            }
            return container
        } catch {
            // Sin la capacidad de iCloud firmada, CloudKit no está disponible: se abre el mismo almacén solo en local. Si
            // tampoco, el error sube a la pantalla de recuperación. Con iCloud pedido, la franja de iCloud lo dice
            // (`ChirograStore.cloudKitOpenFailure`): los cambios quedan en el historial y suben cuando vuelva a abrir bien.
            DeletedCompanies.isEnabled = false
            if wantsSync {
                let nsError = error as NSError
                ChirograStore.cloudKitOpenFailure = "\(nsError.domain) \(nsError.code)"
                NSLog("Chirogra abrió los libros sin iCloud: %@", "\(error)")
            }
            return try ChirograStore.makeContainer()
        }
    }
}

#if os(macOS)
import AppKit

/// En el Mac, iCloud avisa de los cambios de otros aparatos con un aviso push silencioso, y la app tiene que registrarse
/// para recibirlo: sin esto, lo que se guarda en el iPhone o el iPad solo llega al volver a abrir la app del Mac.
final class ChirograAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if UserDefaults.standard.bool(forKey: ChirograStore.syncEnabledKey) {
            NSApplication.shared.registerForRemoteNotifications()
        }
    }

    /// 1.5: el token de este Mac para los avisos de los bancos (canvas, página 5.5).
    func application(_ application: NSApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        BankPush.registered(deviceToken: deviceToken)
    }

    /// 1.5: «hay movimientos nuevos» de un banco: se traen (los de iCloud los atiende CloudKit por su cuenta).
    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        Task { @MainActor in _ = await BankPush.handle(userInfo) }
    }
}
#else
import UIKit

/// 1.5: los avisos push de los bancos en el iPhone y el iPad (canvas, página 5.5). Los de iCloud los atiende CloudKit por
/// su cuenta; aquí solo los de Chirogra.
final class ChirograPhoneDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        BankPush.registered(deviceToken: deviceToken)
    }

    func application(_ application: UIApplication,
                     didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        await BankPush.handle(userInfo) ? .newData : .noData
    }
}
#endif

#if DEBUG
/// `-qa.prueba12 1`: una empresa aparte, «Prueba 1.2 LLC», con un ajuste del contador, un cliente creado y editado, un
/// movimiento del banco dividido y otro excluido con motivo. Solo toca esa empresa; si ya existe, no hace nada.
@MainActor
enum QAVersion12 {
    static func makeTestCompany(in context: ModelContext) {
        let legalName = "Prueba 1.2 LLC"
        guard (try? context.fetch(FetchDescriptor<Company>()))?.contains(where: { $0.legalName == legalName }) == false else { return }
        let savedLimit = Bookkeeper.companyLimit
        Bookkeeper.companyLimit = CompanyLimits.accountant
        defer { Bookkeeper.companyLimit = savedLimit }
        do {
            let books = try Bookkeeper(context: context).forNewCompany()
            try books.setUpCompany(legalName: legalName, displayName: "Prueba 1.2", entityType: .llc, state: "TX")
            func account(_ code: String) throws -> Account {
                guard let found = try books.accounts().first(where: { $0.code == code }) else { throw BookkeepingError.unknownAccount }
                return found
            }
            let checking = try account("1010")
            try books.post(JournalEntryDraft(date: .now, memo: "Prueba 1.2: renta pagada por adelantado", source: .accountantAdjustment,
                                             lines: [.debit(try account("1300").id, 100_000), .credit(try account("6400").id, 100_000)]))
            let customer = Customer(name: "Cliente de prueba 1.2")
            books.insert(customer)
            books.logSave(.customer, id: customer.id, name: customer.name, before: nil, after: AuditSnapshot(customer))
            let before = AuditSnapshot(customer)
            customer.phone = "555-0112"
            books.logSave(.customer, id: customer.id, name: customer.name, before: before, after: AuditSnapshot(customer))
            try context.save()
            let stamp = UUID().uuidString.prefix(8)
            let imported = try books.importStatementLines([
                BankStatementLine(date: .now, amount: -12_000, details: "COSTCO PRUEBA 1.2", externalID: "prueba12-a-\(stamp)"),
                BankStatementLine(date: .now, amount: -1_840, details: "CAFE PRUEBA 1.2", externalID: "prueba12-b-\(stamp)"),
            ], source: .csv, into: checking, applyRules: false).imported
            if imported.count == 2 {
                try books.categorize(imported[0], splitInto: [BankSplitPart(accountID: try account("6500").id, amount: 9_000, memo: "Papel"),
                                                              BankSplitPart(accountID: try account("6650").id, amount: 3_000)])
                try books.ignore(imported[1], reason: "Gasto personal")
            }
            NSLog("Chirogra QA prueba12: %@", "lista")
        } catch {
            NSLog("Chirogra QA prueba12: %@", "error \(error)")
        }
    }
}
#endif
