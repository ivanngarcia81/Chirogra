import ChirograData
import StoreKit
import SwiftUI

/// Suscripción de Chirogra (App Store, StoreKit 2), dos planes mensuales en el grupo «Chirogra», con 14 días de prueba
/// gratis (oferta de introducción):
/// - **Chirogra** (`com.chirogra.app.mensual`): una empresa. $29.99 al mes (decisión del usuario del 9-dic; antes se
///   pensaba en $24.99 de lanzamiento los 3 primeros meses). Los ya suscritos conservan su precio.
/// - **Chirogra para contadores** (`com.chirogra.app.contador.mensual`, nivel superior del grupo): empresas sin límite
///   (`CompanyLimits.accountant`; hasta el 8-nov eran 5). Precio por decidir (en `App/Chirogra.storekit`, $99.99 solo para probar).
/// Los precios los pone App Store Connect, no el código. La misma suscripción vale en iPhone, iPad y Mac (mismo
/// identificador de app). El plan fija `Bookkeeper.companyLimit` (las archivadas cuentan, decisión del 8-nov).
///
/// **Uso libre** (decisión del usuario del 16-nov, tras los testers de Userbrain: 3 de 4 se atascaron con la hoja de
/// planes al empezar): quien nunca se ha suscrito (`canStartTrial`) registra sin pedírsele nada durante
/// `freeUseDays` días desde su primera empresa; después se le ofrece la prueba gratis de 14 días.
///
/// Sin suscripción (la prueba terminó, o nunca empezó y el uso libre ya pasó; `canStartTrial` distingue los avisos)
/// los libros quedan en **solo lectura** (`Bookkeeper.isReadOnly`):
/// se ven, se exportan y se sacan copias de seguridad, pero no se registra nada nuevo. Mientras el producto no exista en
/// App Store Connect (`notConfigured`: antes de publicar, en las copias de prueba) no se bloquea nada, tampoco el número de
/// empresas. Con el plan normal a la venta y el de contadores todavía no, el límite es 1 (decisión del usuario, 8-nov).
@MainActor
@Observable
final class SubscriptionStore {
    static let shared = SubscriptionStore()
    static let productID = "com.chirogra.app.mensual"
    /// Plan para contadores: empresas sin límite. Nivel superior del mismo grupo de suscripciones.
    static let accountantProductID = "com.chirogra.app.contador.mensual"
    /// 1.5: «Chirogra + Bank», el normal con el banco conectado (Plaid). Entre el normal y el de contadores, que también
    /// trae el banco (docs/PLAN-1.5.md).
    static let bankProductID = "com.chirogra.app.banco.mensual"
    static let productIDs = [productID, bankProductID, accountantProductID]
    /// Se encontró el producto alguna vez: desde entonces, sin conexión también se aplica la suscripción.
    private static let configuredKey = "subscriptionStoreConfigured"
    /// Igual para el plan para contadores.
    private static let accountantConfiguredKey = "subscriptionAccountantConfigured"

    /// Plan de la suscripción vigente.
    enum Plan: Equatable {
        case standard, bank, accountant
    }

    /// El plan vigente trae el banco conectado (el de contadores también).
    var includesBank: Bool { plan == .bank || plan == .accountant }

    /// Qué enseña la pantalla de suscripción: los dos planes, o solo el de contadores (al llegar al límite de empresas).
    enum PaywallFocus: Equatable {
        case all, accountant
    }

    enum Status: Equatable {
        /// Todavía no se ha consultado la App Store.
        case unknown
        /// El producto no existe en App Store Connect (antes de publicar): todo abierto.
        case notConfigured
        case subscribed(isTrial: Bool, expires: Date?)
        /// Sin suscripción vigente: solo lectura.
        case lapsed
    }

    private(set) var status: Status = .unknown
    /// Sin suscripción pero con la prueba gratis aún sin usar (nunca se suscribió en esta cuenta de Apple): los avisos
    /// invitan a empezar la prueba en vez de decir que la suscripción terminó.
    private(set) var canStartTrial = false
    private(set) var product: Product?
    private(set) var accountantProduct: Product?
    private(set) var bankProduct: Product?
    /// Plan de la suscripción vigente (`.standard` sin suscripción).
    private(set) var plan: Plan = .standard
    /// Pantalla de suscripción a la vista (la abre la raíz).
    var showsPaywall = false
    /// Qué planes enseña la pantalla de suscripción de la raíz.
    var paywallFocus: PaywallFocus = .all
    @ObservationIgnored private var updates: Task<Void, Never>?

    /// Días de uso libre antes de pedir la suscripción a quien nunca se ha suscrito.
    static let freeUseDays = 7
    /// Inicio del uso libre en `UserDefaults` y en el almacén de clave-valor de iCloud (así reinstalar o estrenar otro
    /// aparato no lo reinicia).
    private static let freeUseStartKey = "freeUse.start"
    /// Inicio del uso libre: la fecha de la primera empresa (la más antigua que se haya visto en cualquier aparato).
    /// `nil` hasta que hay una empresa.
    private(set) var freeUseStart: Date?
    /// «Hoy» para el uso libre; la raíz lo renueva al volver la app al primer plano (`refreshClock`).
    private(set) var now = Date()

    /// Último día del uso libre (`nil` sin empresa todavía).
    var freeUseEnds: Date? {
        freeUseStart.flatMap { Calendar.current.date(byAdding: .day, value: Self.freeUseDays, to: $0) }
    }

    /// Sin suscripción pero en los días de uso libre: se registra como con ella.
    var isInFreeUse: Bool {
        guard status == .lapsed, canStartTrial else { return false }
        guard let freeUseEnds else { return true }
        return now < freeUseEnds
    }

    /// Días de uso libre que quedan (redondeando hacia arriba: el último día cuenta como 1).
    var freeUseDaysLeft: Int {
        guard let freeUseEnds else { return Self.freeUseDays }
        return max(0, Int((freeUseEnds.timeIntervalSince(now) / 86_400).rounded(.up)))
    }

    var isReadOnly: Bool { status == .lapsed && !isInFreeUse }

    /// Apunta la fecha de la primera empresa como inicio del uso libre, quedándose con la más antigua de esta, la
    /// guardada en el aparato y la de iCloud (otro aparato pudo empezar antes).
    func noteFirstCompany(createdAt: Date) {
        guard !qaFixedFreeUse else { return }
        let cloud = NSUbiquitousKeyValueStore.default
        var start = createdAt
        if let stored = cloud.object(forKey: Self.freeUseStartKey) as? Date { start = min(start, stored) }
        if let stored = UserDefaults.standard.object(forKey: Self.freeUseStartKey) as? Date { start = min(start, stored) }
        if let freeUseStart { start = min(start, freeUseStart) }
        if freeUseStart != start { freeUseStart = start }
        if (cloud.object(forKey: Self.freeUseStartKey) as? Date) != start { cloud.set(start, forKey: Self.freeUseStartKey) }
        UserDefaults.standard.set(start, forKey: Self.freeUseStartKey)
    }

    /// `-qa.suscripcion nueva|libre` fija el inicio del uso libre: no se mezcla con el guardado de otras pruebas.
    @ObservationIgnored private var qaFixedFreeUse = false

    /// Renueva «hoy» (al volver al primer plano): el uso libre puede haber terminado mientras la app estaba abierta.
    func refreshClock() {
        now = Date()
    }

    /// El plan para contadores está a la venta (existe en App Store Connect): se puede ofrecer al llegar al límite.
    var sellsAccountantPlan: Bool {
        accountantProduct != nil || UserDefaults.standard.bool(forKey: Self.accountantConfiguredKey)
    }

    /// Copia de TestFlight (compras de prueba, `AppStore.Environment.sandbox`): permite empresas sin límite sin el plan
    /// para contadores, que aún no existe en App Store Connect (decisión del usuario, 8-nov). En la App Store, `false`.
    private(set) var isTestFlight = false

    /// Empresas que permite el plan (archivadas incluidas).
    var companyLimit: Int { Self.companyLimit(status: status, plan: plan, isTestFlight: isTestFlight) }

    /// Sin ningún producto en App Store Connect (`notConfigured`, antes de publicar) no se limita; con el plan
    /// para contadores, tampoco; en TestFlight, tampoco; en todo lo demás, 1 (también si el plan para contadores aún no está a la
    /// venta: decisión del usuario del 8-nov; entonces, al pasar el límite, se avisa en vez de ofrecer el plan).
    static func companyLimit(status: Status, plan: Plan, isTestFlight: Bool = false) -> Int {
        if status == .notConfigured || plan == .accountant || isTestFlight { return CompanyLimits.accountant }
        return CompanyLimits.standard
    }

    /// Pasa el límite del plan a los libros (`Bookkeeper.companyLimit`).
    private func applyLimit() {
        Bookkeeper.companyLimit = companyLimit
    }

    /// Consulta la App Store y escucha las compras, renovaciones y reembolsos (también los de otros aparatos).
    func start() {
        guard updates == nil else { return }
        #if DEBUG
        // `-qa.suscripcion prueba|activa|vencida` (solo Debug): el estado sin preguntar a la App Store.
        // `contador`: el plan para contadores activo. Con estos argumentos el plan para contadores cuenta como a la venta
        // (con `activa` o `prueba`, el límite es 1 y al pasarlo se ofrece el de contadores).
        let qaStatus: Status?
        switch UserDefaults.standard.string(forKey: "qa.suscripcion") {
        case "prueba": qaStatus = .subscribed(isTrial: true, expires: Calendar.current.date(byAdding: .day, value: 14, to: .now))
        case "activa": qaStatus = .subscribed(isTrial: false, expires: Calendar.current.date(byAdding: .month, value: 1, to: .now))
        case "contador":
            qaStatus = .subscribed(isTrial: false, expires: Calendar.current.date(byAdding: .month, value: 1, to: .now))
            plan = .accountant
        case "banco":
            qaStatus = .subscribed(isTrial: false, expires: Calendar.current.date(byAdding: .month, value: 1, to: .now))
            plan = .bank
        case "vencida": qaStatus = .lapsed
        case "nueva":
            // Nunca suscrito y con el uso libre ya pasado: solo lectura con «Probar gratis».
            qaStatus = .lapsed; canStartTrial = true
            freeUseStart = Calendar.current.date(byAdding: .day, value: -(Self.freeUseDays + 1), to: .now)
            qaFixedFreeUse = true
        case "libre":
            // Nunca suscrito y en el segundo de los días de uso libre.
            qaStatus = .lapsed; canStartTrial = true
            freeUseStart = Calendar.current.date(byAdding: .day, value: -1, to: .now)
            qaFixedFreeUse = true
        default: qaStatus = nil
        }
        if let qaStatus {
            status = qaStatus
            UserDefaults.standard.set(true, forKey: Self.accountantConfiguredKey)
            applyLimit()
            return
        }
        #endif
        updates = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    func refresh() async {
        defer { applyLimit() }
        if case .verified(let app)? = try? await AppTransaction.shared, app.environment == .sandbox {
            isTestFlight = true
        }
        if let found = try? await Product.products(for: Self.productIDs) {
            if let monthly = found.first(where: { $0.id == Self.productID }) {
                product = monthly
                UserDefaults.standard.set(true, forKey: Self.configuredKey)
            }
            if let accountant = found.first(where: { $0.id == Self.accountantProductID }) {
                accountantProduct = accountant
                UserDefaults.standard.set(true, forKey: Self.accountantConfiguredKey)
            }
            bankProduct = found.first { $0.id == Self.bankProductID }
        }
        guard product != nil || UserDefaults.standard.bool(forKey: Self.configuredKey) else {
            status = .notConfigured
            return
        }
        // La vigente de cualquiera de los planes; con varias (al cambiar de plan), la del plan más alto: contadores,
        // después con banco, después el normal.
        var current: StoreKit.Transaction?
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, Self.productIDs.contains(transaction.productID), transaction.revocationDate == nil,
               Self.rank(transaction.productID) > (current.map { Self.rank($0.productID) } ?? -1) {
                current = transaction
            }
        }
        if let current {
            plan = switch current.productID {
            case Self.accountantProductID: .accountant
            case Self.bankProductID: .bank
            default: .standard
            }
            status = .subscribed(isTrial: current.offer?.type == .introductory && current.offer?.paymentMode == .freeTrial,
                                 expires: current.expirationDate)
        } else {
            plan = .standard
            canStartTrial = await product?.subscription?.isEligibleForIntroOffer ?? false
            status = .lapsed
        }
    }

    /// Orden de los planes, del más bajo al más alto.
    static func rank(_ productID: String) -> Int {
        switch productID {
        case accountantProductID: 2
        case bankProductID: 1
        default: 0
        }
    }

    /// Hace `action` si se puede registrar; si los libros están en solo lectura, abre la pantalla de suscripción (con el
    /// uso libre se registra).
    func whenWritable(_ action: () -> Void) {
        if isReadOnly { showsPaywall = true } else { action() }
    }
}

enum ChirograLinks {
    /// Condiciones de uso: las estándar de Apple (EULA) mientras no haya unas propias.
    static let termsOfUse = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// Política de privacidad (`sitio/` en GitHub Pages, chirogra.com): en español o en inglés según el idioma de la app.
    static var privacyPolicy: URL? {
        let spanish = Bundle.main.preferredLocalizations.first?.hasPrefix("es") ?? true
        return URL(string: spanish ? "https://chirogra.com/privacidad/" : "https://chirogra.com/privacy/")
    }
    static let manageSubscriptions = URL(string: "https://apps.apple.com/account/subscriptions")!
}

/// Pantalla de suscripción (StoreKit): qué incluye Chirogra, los dos planes mensuales (Chirogra y Chirogra para
/// contadores) con su prueba de 14 días, «Restaurar compras» y los enlaces legales. Al llegar al límite de empresas
/// (`focus: .accountant`) enseña solo el plan para contadores (con el plan normal, StoreKit lo ofrece como mejora). La
/// «×» del sistema la cierra (los libros siguen en solo lectura si no hay suscripción).
struct PaywallView: View {
    var focus: SubscriptionStore.PaywallFocus = .all
    @Environment(\.dismiss) private var dismiss
    private let store = SubscriptionStore.shared
    #if os(macOS)
    @State private var redeeming = false
    @State private var restoring = false
    #endif

    private var hasStandardPlan: Bool {
        if case .subscribed = store.status { return store.plan != .accountant }
        return false
    }

    private var productIDs: [String] {
        focus == .accountant ? [SubscriptionStore.accountantProductID] : SubscriptionStore.productIDs
    }

    var body: some View {
        Group {
            SubscriptionStoreView(productIDs: productIDs) {
                VStack(spacing: Self.headerSpacing) {
                    // El plan general lleva el logotipo (la χ del icono); antes, un libro del sistema (build 21).
                    if focus == .accountant {
                        Image(systemName: "building.2.fill")
                            .font(.system(size: Metrics.stateIcon))
                            .foregroundStyle(Palette.brand)
                            .accessibilityHidden(true)
                    } else {
                        LogoMark(size: Self.logoSize).accessibilityHidden(true)
                    }
                    if focus == .accountant {
                        Text("Chirogra para contadores").font(.largeTitle.bold()).foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center)
                        // «Tu plan es para una empresa» solo a quien ya tiene el plan normal; un contador nuevo aún no
                        // tiene plan (QA del 11-nov).
                        Text(hasStandardPlan
                             ? String(localized: "Tu plan es para una empresa. Con el plan para contadores llevas los libros de todas las empresas que quieras, cada una con sus clientes, facturas, impuestos y reportes.")
                             : String(localized: "Lleva los libros de todas las empresas que quieras, cada una con sus clientes, facturas, impuestos y reportes."))
                            .font(.body).multilineTextAlignment(.center).foregroundStyle(Palette.ink2)
                            // Entero: en el iPad en horizontal salía cortado con «…» (QA del 11-nov).
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 8) {
                            feature("building.2", "Empresas sin límite, cada una con sus libros")
                            feature("list.bullet.rectangle", "Un panel con lo pendiente de cada empresa")
                            feature("externaldrive", "Una copia por empresa para entregársela a tu cliente")
                            feature("icloud", "Los libros y recibos de todas ocupan espacio en tu iCloud")
                        }
                        .padding(.top, 4)
                    } else {
                        Text("Chirogra").font(.largeTitle.bold()).foregroundStyle(Palette.ink)
                        if store.canStartTrial && store.freeUseStart != nil && store.isReadOnly {
                            // Al terminar el uso libre (decisión del 16-nov): que se entienda por qué sale ahora.
                            Text("Tus \(SubscriptionStore.freeUseDays) días de uso libre terminaron. Sigue con 14 días gratis más; hoy no se te cobra nada.")
                                .font(.body.weight(.semibold)).multilineTextAlignment(.center).foregroundStyle(Palette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text("Tus libros completos en tu iPhone, iPad y Mac: facturas, gastos, sales tax y reportes, privados en tu cuenta.")
                            .font(.body).multilineTextAlignment(.center).foregroundStyle(Palette.ink2)
                            // Entero: con los dos planes a la vista sin desplazar, el Mac lo dejaba en una línea con «…».
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 8) {
                            feature("checkmark.seal", "14 días gratis; cancela cuando quieras")
                            feature("doc.text", "Facturas, estimados y cobros")
                            feature("chart.bar.xaxis", "Estado de resultados, balance y sales tax")
                            feature("lock.shield", "Sin servidores: tus datos en tus aparatos e iCloud")
                            feature("building.2", "Para contadores: empresas sin límite")
                        }
                        .padding(.top, 4)
                    }
                    #if os(macOS)
                    macStoreLinks
                    #endif
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                // La pantalla de la tienda pone el idioma de su storefront (en EE. UU., inglés) a lo que lleva dentro:
                // nuestros textos salían en inglés con la app en español (QA del 10-nov). Los botones de StoreKit
                // («Try It Free», «Restore…») siguen el idioma de la tienda y no se pueden cambiar.
                .environment(\.locale, .appText)
            }
            .subscriptionStoreButtonLabel(.multiline)
            #if os(macOS)
            // En el Mac, StoreKit apila estos dos botones con el de suscribirse en la franja fija de abajo y tapaban la
            // tarjeta del segundo plan (13-nov): van como enlaces bajo el texto (`macStoreLinks`).
            .storeButton(.hidden, for: .restorePurchases, .redeemCode)
            #else
            .storeButton(.visible, for: .restorePurchases)
            // «Canjear código»: los códigos de oferta de App Store Connect (regalar la suscripción, decisión del 8-nov).
            .storeButton(.visible, for: .redeemCode)
            #endif
            .subscriptionStorePolicyDestination(url: ChirograLinks.termsOfUse, for: .termsOfService)
            .modifier(PrivacyPolicyLink())
            .onInAppPurchaseCompletion { _, _ in
                await store.refresh()
                if isDone { dismiss() }
            }
        }
        #if os(macOS)
        .offerCodeRedemption(isPresented: $redeeming) { _ in
            Task {
                await store.refresh()
                if isDone { dismiss() }
            }
        }
        #endif
        #if os(macOS)
        // Con un alto máximo: sin él, la hoja pedía ~1200 pt y al salir sola al abrir la app estiraba la ventana más allá
        // de la pantalla (QA del 10-nov). El contenido de la tienda se desplaza. 760 de alto (antes 680) y el encabezado
        // más compacto: así los dos planes se ven enteros encima del botón de suscribirse (13-nov). La de contadores,
        // con un solo plan, cabe en 680.
        .frame(minWidth: 480, idealWidth: 520, minHeight: 560, idealHeight: focus == .accountant ? 680 : 760, maxHeight: 760)
        #endif
    }

    #if os(macOS)
    private static let headerSpacing: CGFloat = 10
    private static let logoSize: CGFloat = 52
    #else
    private static let headerSpacing: CGFloat = 14
    private static let logoSize: CGFloat = 64
    #endif

    /// Ya tiene lo que se le ofrecía: con el plan para contadores a la vista, ese plan; si no, cualquier suscripción.
    private var isDone: Bool { focus == .accountant ? store.plan == .accountant : !store.isReadOnly }

    #if os(macOS)
    /// «Restaurar compras» y «Canjear código» del Mac, como enlaces bajo el texto.
    private var macStoreLinks: some View {
        HStack(spacing: 18) {
            Button(restoring ? "Restaurando…" : "Restaurar compras") { restore() }
                .disabled(restoring)
            // Los códigos de oferta de App Store Connect (regalar la suscripción, decisión del 8-nov).
            Button("Canjear código") { redeeming = true }
        }
        .buttonStyle(.link)
        .font(.subheadline)
        .padding(.top, 4)
    }

    private func restore() {
        restoring = true
        Task {
            try? await AppStore.sync()
            await store.refresh()
            restoring = false
            if isDone { dismiss() }
        }
    }
    #endif

    private func feature(_ systemImage: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text).foregroundStyle(Palette.ink) } icon: { Image(systemName: systemImage).foregroundStyle(Palette.brand) }
            .font(.subheadline)
    }
}

/// La hoja de los tres planes para quien aún no tiene plan (canvas «Chirogra — 1.5», `PlanesPrueba`, `PlanesVencida`).
struct FirstPlanSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BankPlansView(origin: .firstPlan)
                #if os(macOS)
                // Mac (canvas `MacHoja`, planes): los tres en fila, «Cancelar» en la fila de botones y Esc.
                .safeAreaPadding(.top, 20)
                .environment(\.bankSheetCancel, { dismiss() })
                .onExitCommand { dismiss() }
                #else
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar", systemImage: "xmark") { dismiss() }.headerButton()
                    }
                    ToolbarItem(placement: .principal) { Text("Planes").font(.headline) }
                }
                .inlineTitle()
                #endif
        }
        #if os(macOS)
        .frame(minWidth: 760, idealWidth: 760, minHeight: 400, idealHeight: 420)
        #endif
    }
}

private struct PrivacyPolicyLink: ViewModifier {
    func body(content: Content) -> some View {
        if let url = ChirograLinks.privacyPolicy {
            content.subscriptionStorePolicyDestination(url: url, for: .privacyPolicy)
        } else {
            content
        }
    }
}

/// Aviso fijo arriba mientras los libros están en solo lectura, con «Suscribirme».
struct ReadOnlyBanner: View {
    private let store = SubscriptionStore.shared

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill").foregroundStyle(Palette.warning).accessibilityHidden(true)
            Text(store.canStartTrial
                 ? "Solo lectura: empieza tu prueba gratis de 14 días para registrar. Puedes ver tus libros y sacar copias."
                 : "Solo lectura: tu suscripción terminó. Puedes ver tus libros y sacar copias.")
                .font(.subheadline).foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            // El principal de la app del ancho de su texto, no el relleno del sistema (repaso visual, build 56).
            Button(store.canStartTrial ? "Probar gratis" : "Suscribirme") { store.showsPaywall = true }
                .buttonStyle(.primaryCompact)
                .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Palette.surface)
        // Todo el aviso abre la suscripción: el botón pequeño medía 28 pt (QA del 10-nov, mínimo 44).
        .contentShape(Rectangle())
        .onTapGesture { store.showsPaywall = true }
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Mac: el aviso de solo lectura al pie de la barra lateral, encima de la empresa.
struct ReadOnlySidebarNote: View {
    private let store = SubscriptionStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Solo lectura", systemImage: "lock.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink)
            Text(store.canStartTrial
                 ? "Empieza tu prueba gratis de 14 días para registrar. Puedes ver tus libros y sacar copias."
                 : "Tu suscripción terminó. Puedes ver tus libros y sacar copias.")
                .font(.subheadline).foregroundStyle(Palette.ink2)
                // Sin `fixedSize` vertical: al crear la ventana la barra lateral mide casi cero de ancho, y el texto
                // entero pedía una altura enorme que estiraba la ventana más allá de la pantalla (QA del 10-nov).
                .lineLimit(2...6)
            Button(store.canStartTrial ? "Probar gratis" : "Suscribirme") { store.showsPaywall = true }
                .buttonStyle(.borderedProminent).tint(Palette.brandFill).controlSize(.small)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 8)
    }
}

/// «Suscripción» en Ajustes › iCloud, copias y seguridad: el estado y «Administrar suscripción» o «Ver planes».
struct SubscriptionSection: View {
    @Environment(\.openURL) private var openURL
    private let store = SubscriptionStore.shared
    #if os(iOS)
    @State private var managing = false
    #endif
    @State private var redeeming = false

    var body: some View {
        if store.status != .notConfigured && store.status != .unknown {
            SettingsSection {
                HStack(spacing: 12) {
                    IconTile(systemImage: "star.fill", foreground: store.isReadOnly ? Palette.gray : Palette.brand)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.plan == .accountant && !store.isReadOnly ? "Chirogra para contadores" : "Chirogra")
                            .foregroundStyle(Palette.ink)
                        Text(statusText).font(.footnote).foregroundStyle(store.isReadOnly ? Palette.warning : Palette.ink2)
                    }
                    Spacer(minLength: 8)
                    if store.isReadOnly || store.isInFreeUse {
                        Button(store.canStartTrial ? "Probar gratis" : "Ver planes") { store.showsPaywall = true }
                    } else {
                        Button("Administrar") { manage() }
                    }
                }
                .buttonStyle(.borderless)
                // Con el plan normal: el de contadores (empresas sin límite), si está a la venta.
                if store.plan == .standard && store.sellsAccountantPlan && !store.isReadOnly {
                    Button("Plan para contadores: empresas sin límite…") {
                        CompanyHub.shared.sheet = .accountantPlan
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Palette.brand)
                }
                // Un código de regalo (código de oferta de App Store Connect) se canjea sin salir de la app.
                Button("Canjear código") { redeeming = true }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Palette.brand)
            } header: {
                SectionLabel(text: String(localized: "Suscripción"))
            }
            #if os(iOS)
            .manageSubscriptionsSheet(isPresented: $managing)
            #endif
            .offerCodeRedemption(isPresented: $redeeming) { _ in
                Task { await store.refresh() }
            }
        }
    }

    private var statusText: String {
        switch store.status {
        case .subscribed(let isTrial, let expires):
            // Con el formato del resto de la app («10 dic 2026»), no el del sistema («dic 10, 2026»).
            let day = expires?.shortDate ?? ""
            return isTrial ? String(localized: "Prueba gratis hasta el \(day)") : String(localized: "Activa · se renueva el \(day)")
        case .lapsed:
            if store.isInFreeUse {
                return store.freeUseDaysLeft == 1
                    ? String(localized: "Uso libre: queda 1 día · después, prueba gratis de 14 días")
                    : String(localized: "Uso libre: quedan \(store.freeUseDaysLeft) días · después, prueba gratis de 14 días")
            }
            return store.canStartTrial ? String(localized: "Prueba gratis de 14 días sin empezar · solo lectura")
                                       : String(localized: "Sin suscripción · solo lectura")
        case .unknown, .notConfigured: return ""
        }
    }

    private func manage() {
        #if os(iOS)
        managing = true
        #else
        openURL(ChirograLinks.manageSubscriptions)
        #endif
    }
}
