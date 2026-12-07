import ChirograCore
import ChirograData
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// Logos de los comercios (1.5, canvas página «6 · Logos de los comercios»; esquema 8, docs/DATOS-V8.md). Cada
// movimiento lleva delante una placa de 32 pt (16 en la tabla del Mac): el logo que da Plaid (PNG de 100×100) en un
// cuadrado redondeado con fondo blanco y un filete, o, si no hay logo, el icono de su categoría en gris. Los bancos
// siguen en círculo (`BankLogo`), así no se confunden. Mientras baja el logo, o sin conexión, sale el icono.

// MARK: - Qué sale sin logo

/// El icono de un movimiento sin logo (canvas `Categorias`): la categoría de Plaid agrupada en once, el cheque, el
/// eslabón (del banco, sin logo ni categoría) o la hoja (importado de un archivo).
enum MerchantGlyph: String, CaseIterable {
    case food, shop, transport, travel, services, home, income, transfer, loan, fee, check, bank, file

    init(_ transaction: BankTransaction) {
        guard transaction.source == .plaid else { self = .file; return }
        if !transaction.checkNumber.isEmpty { self = .check; return }
        self = Self(plaidCategory: transaction.merchantCategory) ?? .bank
    }

    /// `personal_finance_category.primary` de Plaid → el grupo del canvas. `nil` si no hay o no se conoce.
    init?(plaidCategory: String) {
        switch plaidCategory.uppercased() {
        case "FOOD_AND_DRINK": self = .food
        case "GENERAL_MERCHANDISE", "HOME_IMPROVEMENT", "ENTERTAINMENT": self = .shop
        case "TRANSPORTATION": self = .transport
        case "TRAVEL": self = .travel
        case "GENERAL_SERVICES", "PERSONAL_CARE", "MEDICAL", "GOVERNMENT_AND_NON_PROFIT": self = .services
        case "RENT_AND_UTILITIES": self = .home
        case "INCOME": self = .income
        case "TRANSFER_IN", "TRANSFER_OUT": self = .transfer
        case "LOAN_PAYMENTS", "LOAN_DISBURSEMENTS": self = .loan
        case "BANK_FEES": self = .fee
        default: return nil
        }
    }

    var systemImage: String {
        switch self {
        case .food: "fork.knife"
        case .shop: "bag"
        case .transport: "car"
        case .travel: "airplane"
        case .services: "briefcase"
        case .home: "house"
        case .income: "arrow.down.to.line"
        case .transfer: "arrow.left.arrow.right"
        case .loan: "percent"
        case .fee: "building.columns"
        case .check: "checkmark.rectangle"
        case .bank: "link"
        case .file: "doc"
        }
    }

    var title: String {
        switch self {
        case .food: String(localized: "Comida y bebida")
        case .shop: String(localized: "Tiendas")
        case .transport: String(localized: "Transporte")
        case .travel: String(localized: "Viajes")
        case .services: String(localized: "Servicios")
        case .home: String(localized: "Renta y servicios públicos")
        case .income: String(localized: "Ingresos")
        case .transfer: String(localized: "Transferencias")
        case .loan: String(localized: "Pagos de préstamos")
        case .fee: String(localized: "Comisiones del banco")
        case .check: String(localized: "Cheque")
        case .bank: String(localized: "Del banco, sin logo ni categoría")
        case .file: String(localized: "Importado de un archivo")
        }
    }
}

extension BankTransaction {
    /// 1.5 (canvas «6 · Logos»): el nombre limpio del comercio si Plaid lo reconoció («Home Depot»); si no, la
    /// descripción del banco (o, si no hay, el beneficiario que puso una regla o el usuario).
    var shownTitle: String {
        if source == .plaid, !payee.isEmpty { return payee }
        return details.isEmpty ? payee : details
    }

    /// El texto tal como lo escribe el banco («THE HOME DEPOT #6512»), debajo del nombre en el detalle y en la tabla del
    /// Mac. `nil` si es el mismo que el título.
    var bankText: String? {
        let raw = source == .plaid && !memo.isEmpty ? memo : details
        guard !raw.isEmpty, raw.compare(shownTitle, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame else { return nil }
        return raw
    }

    /// «Comida y bebida»: cómo lo marca el banco (la categoría de Plaid), para «El banco lo marca como…». `nil` si no
    /// trae categoría.
    var plaidCategoryTitle: String? {
        MerchantGlyph(plaidCategory: merchantCategory)?.title
    }

    /// El logo del comercio, si hay una dirección que se pueda bajar (`https` de Plaid).
    var merchantLogo: URL? { MerchantLogoStore.allowedURL(merchantLogoURL) }
}

// MARK: - La placa

/// Logo del comercio o, sin él, el icono de la categoría (canvas `Opciones`: cuadrado redondeado de 32 pt; con 44 el PNG
/// ya se ve borroso). Sobre una fila elegida, el icono va en blanco.
struct MerchantPlate: View {
    let logo: URL?
    let glyph: MerchantGlyph
    /// Lado con el tamaño de letra normal: 32 en las filas y el detalle, 16 en la tabla del Mac, 18 en la leyenda.
    var size: CGFloat = 32
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @Environment(\.isMasterRowSelected) private var isMasterSelected
    @Environment(\.backgroundProminence) private var prominence
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: Image?

    init(transaction: BankTransaction, size: CGFloat = 32) {
        logo = transaction.merchantLogo
        glyph = MerchantGlyph(transaction)
        self.size = size
    }

    init(glyph: MerchantGlyph, size: CGFloat) {
        logo = nil
        self.glyph = glyph
        self.size = size
    }

    var body: some View {
        // Con letra muy grande crece, pero poco: el PNG es de 100 px.
        let side = (size * min(scale, 1.4)).rounded()
        let shape = RoundedRectangle(cornerRadius: (side * 0.24).rounded(), style: .continuous)
        let selected = isMasterSelected || prominence == .increased
        // Uno ya bajado sale en el primer dibujo, sin pasar por el icono.
        let shown = image ?? logo.flatMap { MerchantLogoStore.shared.cached($0) }
        Group {
            if let image = shown {
                image.resizable().interpolation(.high).scaledToFit()
                    .frame(width: side, height: side)
                    .background(Color.white)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(colorScheme == .dark ? Color.white.opacity(0.2) : Color.black.opacity(0.14), lineWidth: 0.5))
                    .accessibilityHidden(true)
            } else {
                Image(systemName: glyph.systemImage)
                    .font(.system(size: side * (side <= 18 ? 0.56 : 0.5), weight: side <= 18 ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.onBrandFill : Palette.ink2)
                    .frame(width: side, height: side)
                    .background(selected ? Color.white.opacity(0.22) : Palette.surface2, in: shape)
                    .accessibilityLabel(Text(glyph.title))
            }
        }
        .task(id: logo) {
            guard let logo else { image = nil; return }
            image = MerchantLogoStore.shared.cached(logo)
            if image == nil { image = await MerchantLogoStore.shared.image(for: logo) }
        }
    }
}

/// «[hoja] Importado de un archivo · [eslabón] Del banco, sin logo ni categoría», debajo de la lista (canvas `Revisar`).
struct MerchantPlateLegend: View {
    let glyphs: [MerchantGlyph]

    var body: some View {
        HStack(spacing: 16) {
            ForEach(glyphs, id: \.self) { glyph in
                HStack(spacing: 6) {
                    MerchantPlate(glyph: glyph, size: 18).accessibilityHidden(true)
                    Text(glyph.title)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Las de la leyenda que salen en estos movimientos (sin ninguna, no hay leyenda).
    static func glyphs(in transactions: [BankTransaction]) -> [MerchantGlyph] {
        let shown = Set(transactions.lazy.filter { $0.merchantLogo == nil }.map { MerchantGlyph($0) })
        return [MerchantGlyph.file, .bank].filter(shown.contains)
    }
}

// MARK: - Bajar y guardar los logos

/// Baja los logos y los guarda: en memoria los ya dibujados y en disco (caché de `URLSession`, en Caches) los PNG, así
/// la lista no los vuelve a pedir. Solo de los servidores de Plaid: el logo es de un comercio en el que gastó el usuario
/// y no se pide a nadie más.
@MainActor
final class MerchantLogoStore {
    static let shared = MerchantLogoStore()

    private let memory = NSCache<NSURL, PlatformImageBox>()
    private var loading: [URL: Task<Image?, Never>] = [:]
    /// Los que fallaron en esta sesión (404, sin conexión): no se reintentan hasta abrir de nuevo la app.
    private var failed = Set<URL>()
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("LogosComercios", isDirectory: true)
        configuration.urlCache = URLCache(memoryCapacity: 2 * 1024 * 1024, diskCapacity: 40 * 1024 * 1024, directory: folder)
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.timeoutIntervalForRequest = 20
        configuration.httpAdditionalHeaders = ["Accept": "image/png,image/*"]
        return URLSession(configuration: configuration)
    }()

    /// La dirección si es `https` de Plaid (`plaid.com` o un subdominio); si no, `nil`.
    nonisolated static func allowedURL(_ text: String) -> URL? {
        guard !text.isEmpty, let url = URL(string: text), url.scheme == "https", let host = url.host?.lowercased(),
              host == "plaid.com" || host.hasSuffix(".plaid.com") else { return nil }
        return url
    }

    func cached(_ url: URL) -> Image? {
        memory.object(forKey: url as NSURL)?.image
    }

    func image(for url: URL) async -> Image? {
        if let image = cached(url) { return image }
        guard !failed.contains(url) else { return nil }
        if let task = loading[url] { return await task.value }
        let session = session
        let task = Task<Image?, Never> {
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 1_000_000 else { return nil }
            return PlatformImageBox(data: data)?.image
        }
        loading[url] = task
        let image = await task.value
        loading[url] = nil
        if let image { memory.setObject(PlatformImageBox(image: image), forKey: url as NSURL) } else { failed.insert(url) }
        return image
    }
}

/// Envoltorio para guardar un `Image` en `NSCache` (que pide una clase).
final class PlatformImageBox {
    let image: Image

    init(image: Image) { self.image = image }

    init?(data: Data) {
        #if canImport(UIKit)
        guard let platform = UIImage(data: data) else { return nil }
        image = Image(uiImage: platform)
        #else
        guard let platform = NSImage(data: data) else { return nil }
        image = Image(nsImage: platform)
        #endif
    }
}
