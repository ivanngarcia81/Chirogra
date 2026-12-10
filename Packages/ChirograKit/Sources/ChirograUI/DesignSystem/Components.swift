import ChirograCore
import ChirograData
import SwiftUI

// MARK: - Formato

extension Int64 {
    /// Centavos → "$1,250.00".
    var money: String { Self.minusSign(Money(minorUnits: self).formatted()) }
    /// Centavos → "$1,250": cifras clave del canvas, sin centavos (redondeado).
    var moneyWhole: String {
        Self.minusSign(Money(minorUnits: self).decimalValue.formatted(.currency(code: "USD").precision(.fractionLength(0))))
    }

    /// El signo menos tipográfico («−$293.14»), el mismo que ya usaban los movimientos y los descuentos: el formato del
    /// sistema pone el guion («-$293.14») y en una misma pantalla salían los dos (QA del 10-nov).
    private static func minusSign(_ text: String) -> String {
        text.hasPrefix("-") ? "\u{2212}" + text.dropFirst() : text
    }
}

extension View {
    /// Columna de importe de ancho fijo: en una línea, y se encoge un poco antes que partirse. Los anchos se midieron con
    /// «$2,400.00»; con otros formatos («2 400,00 US$», región de Ucrania) el «US$» bajaba a una segunda línea (Yurii S.,
    /// iPad, build 65). Igual que las cifras del PDF (`ReportPDF`).
    func amountColumn(_ width: CGFloat) -> some View {
        lineLimit(1).minimumScaleFactor(0.7).frame(width: width, alignment: .trailing)
    }
}

extension Locale {
    /// Locales de las fechas para un idioma y una región. `numeric` es el idioma con la región del dispositivo,
    /// así el orden de las fechas en cifras sigue la región (DISEÑO §7.4: en EE. UU., «11/16/2026» también en
    /// español). `text`, para fechas con el mes en letra, es igual salvo en español de EE. UU., donde se usa el de
    /// Latinoamérica: escribe «16 nov 2026» como el canvas (es_US escribe «nov 16, 2026»).
    nonisolated static func dateLocales(language: String, region: String) -> (numeric: Locale, text: Locale) {
        let numeric = Locale(identifier: "\(language)_\(region)")
        return (numeric, language == "es" && region == "US" ? Locale(identifier: "es_419") : numeric)
    }

    nonisolated private static let appDates: (numeric: Locale, text: Locale) = {
        let language = (Bundle.main.preferredLocalizations.first ?? Locale.current.language.languageCode?.identifier ?? "es")
            .prefix(2)
        return dateLocales(language: String(language), region: Locale.current.region?.identifier ?? "US")
    }()

    /// Fechas en cifras («11/16/2026»): idioma de la app y región del dispositivo.
    nonisolated static var app: Locale { appDates.numeric }
    /// Fechas con el mes en letra («16 nov 2026»). También va en el entorno de SwiftUI, para que los selectores de
    /// fecha salgan en el idioma de la app y no en el del sistema.
    nonisolated static var appText: Locale { appDates.text }
}

extension FormatStyle where Self == Date.FormatStyle {
    /// Como `.dateTime`, pero con `Locale.appText` (las fechas de la app llevan el mes en letra).
    nonisolated static var appDateTime: Date.FormatStyle { Date.FormatStyle(locale: .appText) }
}

extension Date {
    /// Mes en tres letras como en el canvas («sep», «oct»; la abreviatura del sistema en español es «sept.»).
    var shortMonth: String { formatted(.appDateTime.month(.wide)).prefix(3).lowercased() }
}

extension Date {
    var shortDate: String { formatted(.appDateTime.day().month(.abbreviated).year()) }
    var dayMonth: String { formatted(.appDateTime.day().month(.abbreviated)) }
    /// «20 nov 2026, 14:05»: `shortDate` con la hora (copias de seguridad, historial; repaso visual, build 56).
    var shortDateTime: String { formatted(.appDateTime.day().month(.abbreviated).year().hour().minute()) }
    /// «Octubre de 2026»: solo la primera letra en mayúscula (`capitalized` daría «Octubre De 2026»).
    var monthYear: String { formatted(.appDateTime.month(.wide).year()).sentenceCased }
    /// «vence Oct 28» con espacios de no separación: en una fila estrecha se parte antes, nunca dentro.
    var dueLabel: String { String(localized: "vence \(dayMonth)").replacingOccurrences(of: " ", with: "\u{00A0}") }
}

extension RawRepresentable where RawValue == String {
    /// Texto visible de un enum cuyo `rawValue` es la etiqueta en español: se busca en el catálogo en tiempo de ejecución.
    /// El compilador no extrae estos textos; están añadidos a mano en `App/Localizable.xcstrings`.
    var localizedTitle: String { String(localized: String.LocalizationValue(rawValue)) }
}

extension String {
    /// Primera letra en mayúscula y el resto tal cual, como se escribe en español.
    nonisolated var sentenceCased: String { prefix(1).uppercased() + dropFirst() }
}

extension View {
    /// Hoja de un editor: en el iPad, alta como una página y de 760 pt de ancho como máximo; con texto de
    /// accesibilidad, del tamaño de página en todas partes. La hoja de formulario del iPad (~580×660 pt) cortaba la
    /// factura por abajo aunque sobraba pantalla. En el iPhone no cambia nada y en el Mac conserva su tamaño.
    func editorSheetSizing() -> some View { modifier(EditorSheetSizing()) }
}

private struct EditorSheetSizing: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Se mira el aparato y no la clase de tamaño: dentro de la hoja de formulario la clase ya es compacta.
    private var isPad: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    func body(content: Content) -> some View {
        // El «Tutorial completo» explica también los editores: su velo va encima de la barra de la hoja.
        if dynamicTypeSize.isAccessibilitySize {
            content.recorridoEnHoja().presentationSizing(.page)
        } else if isPad {
            content.recorridoEnHoja().presentationSizing(EditorPageSizing())
        } else {
            content.recorridoEnHoja()
        }
    }
}

/// Alto de página y un ancho según la ventana: 760 pt en vertical (la hoja de página ocupaba casi toda la pantalla) y
/// hasta 980 pt en horizontal (la hoja de página del sistema daba ~650 pt en el iPad de 12,9″ y la tabla de líneas de
/// la factura iba apretada, 2-nov). Siempre deja 32 pt de margen a cada lado de la ventana.
private struct EditorPageSizing: PresentationSizing {
    static let portraitWidth: CGFloat = 760
    static let landscapeWidth: CGFloat = 980

    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        var size = PagePresentationSizing.page.proposedSize(for: root, context: context)
        #if os(iOS)
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.coordinateSpace.bounds.size
        #else
        let window: CGSize? = nil
        #endif
        guard let window else {
            size.width = min(size.width ?? Self.portraitWidth, Self.portraitWidth)
            return size
        }
        let target = window.width > window.height ? Self.landscapeWidth : Self.portraitWidth
        size.width = min(target, window.width - 64)
        return size
    }
}

/// Testigo de un editor abierto: vive en el estado de la vista, así que desaparece con ella.
final class EditorToken {}

/// Cambios sin guardar de los editores abiertos. Lo consulta la barra lateral antes de cambiar de pantalla: rehacer la
/// vista dividida cierra el editor y se perdería lo escrito. Cada editor se registra con su propio testigo, para que
/// una hoja abierta encima (p. ej. un cliente nuevo desde la factura) no borre el estado del editor de debajo. El
/// registro guarda el testigo de forma débil: si la vista del editor ya no existe, deja de contar aunque `onDisappear`
/// no haya llegado (o haya llegado antes que el último aviso de cambios).
@Observable
final class UnsavedChanges {
    private struct Entry {
        weak var token: EditorToken?
        let discard: () -> Void
    }

    @ObservationIgnored private var entries: [ObjectIdentifier: Entry] = [:]

    /// Solo cuentan los editores que siguen existiendo.
    var hasChanges: Bool { entries.values.contains { $0.token != nil } }

    /// `discard`: lo que hace el editor al descartar (p. ej. borrar el borrador que guardó la vista previa).
    func report(_ editor: EditorToken, hasChanges: Bool, discard: @escaping () -> Void = {}) {
        entries = entries.filter { $0.value.token != nil }
        entries[ObjectIdentifier(editor)] = hasChanges ? Entry(token: editor, discard: discard) : nil
    }

    func remove(_ editor: EditorToken) { entries[ObjectIdentifier(editor)] = nil }

    /// Hasta cuándo puede cambiar el registro por un aviso de «Cancelar»: en el iPad, un toque en la barra lateral
    /// llega antes que la acción de «Descartar», que se ejecuta mientras el aviso se cierra.
    @ObservationIgnored private(set) var settlingUntil: Date?

    /// Un aviso de «Cancelar» se abre (`isOpen`) o se cierra: mientras está abierto, y un momento después, su acción
    /// aún puede retirar el editor.
    func confirmation(isOpen: Bool, settleFor seconds: TimeInterval = 1.2, now: Date = .now) {
        settlingUntil = isOpen ? .distantFuture : now.addingTimeInterval(seconds)
    }

    func isSettling(at now: Date = .now) -> Bool { settlingUntil.map { now < $0 } ?? false }

    func removeAll() { entries = [:]; settlingUntil = nil }

    func discardAll() {
        entries.values.filter { $0.token != nil }.forEach { $0.discard() }
        entries = [:]
    }
}

extension View {
    /// Editor que se puede descartar: compara `value` (lo que escribe el usuario) con lo que había al abrirlo y, si
    /// hay cambios, «Cancelar» pregunta antes de cerrarlo (con el aviso anclado al botón), la hoja no se cierra
    /// deslizando y la barra lateral pregunta antes de cambiar de pantalla.
    ///
    /// `token` es el testigo del editor: al guardar, el editor lo retira de `UnsavedChanges` antes de cerrarse, porque
    /// durante la animación de salida seguiría contando y la barra lateral preguntaría sin ningún editor a la vista.
    func discardableEditor<Value: Equatable>(tracking value: Value, token: EditorToken,
                                             onDiscard: @escaping () -> Void = {}) -> some View {
        modifier(DiscardableEditor(value: value, token: token, onDiscard: onDiscard))
    }

    /// Informa de los cambios de un editor que pone su propio «Cancelar» (la factura, que además conserva borradores).
    func reportsUnsavedChanges(_ hasChanges: Bool, token: EditorToken, onDiscard: @escaping () -> Void = {}) -> some View {
        modifier(UnsavedChangesReporter(hasChanges: hasChanges, token: token, onDiscard: onDiscard))
    }
}

private struct DiscardableEditor<Value: Equatable>: ViewModifier {
    let value: Value
    let token: EditorToken
    let onDiscard: () -> Void
    @Environment(\.unsavedChanges) private var unsavedChanges
    /// El cierre del editor, leído aquí y no dentro del botón de la barra: en una hoja del Mac, el `dismiss` de un
    /// ítem de la barra no cerraba la hoja («Cancelar», «Descartar» y Escape no hacían nada).
    @Environment(\.dismiss) private var dismiss
    @State private var baseline: Value?
    /// Se toma la referencia tras el primer ciclo, cuando el editor ya cargó sus datos y valores por defecto.
    @State private var readyForBaseline = false

    private var hasChanges: Bool { baseline.map { $0 != value } ?? false }

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CancelEditorButton(hasChanges: hasChanges, close: dismiss) { onDiscard(); unsavedChanges?.remove(token) }
                }
            }
            .interactiveDismissDisabled(hasChanges)
            .reportsUnsavedChanges(hasChanges, token: token, onDiscard: onDiscard)
            .onAppear { if baseline == nil { Task { @MainActor in readyForBaseline = true } } }
            .onChange(of: readyForBaseline) { if baseline == nil { baseline = value } }
    }
}

private struct UnsavedChangesReporter: ViewModifier {
    let hasChanges: Bool
    let token: EditorToken
    let onDiscard: () -> Void
    @Environment(\.unsavedChanges) private var unsavedChanges
    /// Solo informa mientras el editor está en pantalla, sea cual sea el orden de los avisos.
    @State private var isVisible = false

    func body(content: Content) -> some View {
        content
            .onAppear { isVisible = true; report() }
            .onChange(of: hasChanges) { report() }
            .onDisappear { isVisible = false; unsavedChanges?.remove(token) }
    }

    private func report() {
        unsavedChanges?.report(token, hasChanges: hasChanges && isVisible, discard: onDiscard)
    }
}

/// «Cancelar» de un editor: con cambios, pregunta «¿Descartar los cambios?» antes de cerrarlo. `onDiscard` se llama
/// justo antes de cerrar (y retira el registro de cambios sin esperar a que termine la animación).
struct CancelEditorButton: View {
    let hasChanges: Bool
    /// El cierre del editor que lo pone (ver `DiscardableEditor`).
    let close: DismissAction
    var onDiscard: () -> Void = {}
    @Environment(\.unsavedChanges) private var unsavedChanges
    @State private var confirming = false

    var body: some View {
        Button("Cancelar") { if hasChanges { confirming = true } else { close() } }
            .confirmationDialog("¿Descartar los cambios?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) { onDiscard(); close() }
                Button("Seguir editando", role: .cancel) {}
            }
            .onChange(of: confirming) { unsavedChanges?.confirmation(isOpen: confirming) }
            .headerButton()
    }
}

extension EnvironmentValues {
    @Entry var unsavedChanges: UnsavedChanges?
}


// MARK: - Tipografía

/// Estilos del tablero «Sistema nativo» (SF Pro con Dynamic Type): `.largeTitle` para el título de pantalla,
/// `.title3` bold para el título de un grupo, `.body` para filas, `.subheadline` para detalles y `.footnote` para
/// subtítulos de fila, estados y encabezados de sección. En el Mac los mismos estilos dan 13 pt de cuerpo.
extension Font {
    /// Cifras destacadas (efectivo, totales). El tamaño del canvas se traduce al estilo de texto más cercano para que
    /// escale con Dynamic Type.
    static func amount(_ size: CGFloat) -> Font {
        let style: Font.TextStyle = switch size {
        case 34...: .largeTitle
        case 26..<34: .title
        case 21..<26: .title2
        case 18..<21: .title3
        default: .headline
        }
        return .system(style, weight: .bold).monospacedDigit()
    }
    #if os(macOS)
    /// Título de una caja del Mac («Ingresos y gastos · 12 meses»): 13 pt bold.
    static let cardTitle = Font.headline
    /// Cabeceras de tabla y de inspector del Mac: 11 pt semibold.
    static let label = Font.subheadline.weight(.semibold)
    #else
    /// Título de un grupo («Ingresos y gastos», «Por cobrar»): `.title3` bold, fuera de la tarjeta.
    static let cardTitle = Font.title3.weight(.bold)
    /// Encabezados de sección y etiquetas pequeñas: `.footnote` (13 pt), en tipo oración.
    static let label = Font.footnote
    #endif
}

// MARK: - Superficies

/// Tarjeta: la celda de una lista agrupada (radio 24, `secondarySystemGroupedBackground`); en el Mac, la caja del
/// canvas (fondo alterno, borde fino de `separator`, radio 12).
struct CardModifier: ViewModifier {
    var padding: CGFloat = Metrics.cardPadding

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Palette.surface, in: shape)
            #if os(macOS)
            .macElevation(cornerRadius: Metrics.cardRadius)
            #else
            .padElevation(cornerRadius: Metrics.cardRadius)
            #endif
    }
}

#if os(iOS)
extension View {
    /// En el iPad, las tarjetas se levantan del suelo gris como en el Mac (decisión del usuario del 8-nov, «como
    /// Tamio»): filo de medio punto y sombra corta. En el iPhone no cambia nada.
    func padElevation(cornerRadius: CGFloat) -> some View {
        modifier(PadElevation(cornerRadius: cornerRadius))
    }
}

private struct PadElevation: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .overlay(shape.strokeBorder(Color.primary.opacity(scheme == .dark ? 0.12 : 0.08), lineWidth: 0.5))
                .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.05), radius: 1.5, y: 1)
        } else {
            content
        }
    }
}
#endif

#if os(macOS)
extension View {
    /// Lo que levanta una tarjeta del suelo en el Mac (como Tamio): filo de medio punto y sombra muy corta. En claro
    /// la tarjeta es blanca como antes era el suelo; lo que dibuja su borde es el filo. En oscuro, sin sombra.
    func macElevation(cornerRadius: CGFloat) -> some View {
        modifier(MacElevation(cornerRadius: cornerRadius))
    }
}

private struct MacElevation: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .overlay(shape.strokeBorder(Color.primary.opacity(scheme == .dark ? 0.12 : 0.10), lineWidth: 0.5))
            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.05), radius: 1.5, y: 1)
    }
}
#endif

extension View {
    func card(padding: CGFloat = Metrics.cardPadding) -> some View { modifier(CardModifier(padding: padding)) }

    /// Campo con fondo fuera de un `Form` (líneas de la factura y del asiento, fichas del Mac): en iPhone e iPad, el
    /// relleno del sistema (canvas `--fill`); en el Mac, el campo redondeado del sistema (canvas `.tf`).
    func fieldBox() -> some View {
        #if os(macOS)
        textFieldStyle(.roundedBorder)
        #else
        textFieldStyle(.plain)
            .padding(.horizontal, 10)
            // Arriba y abajo también: en un campo de varias líneas («Notas y términos» de la factura) el texto quedaba
            // pegado al borde de arriba (captura del usuario, 21-nov). En los de una línea no cambia nada: caben en 38.
            .padding(.vertical, 8)
            .frame(minHeight: 38)
            .background(Palette.surface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        #endif
    }

    /// Fondo de pantalla (`systemGroupedBackground`; en el Mac, el de la ventana), en listas y en vistas con scroll.
    func screenBackground() -> some View {
        scrollContentBackground(.hidden).background(Palette.background)
    }

    /// Título de pantalla (§7.4, decisión del usuario): en el iPad, grande dentro de la barra de vidrio del sistema,
    /// junto al botón de la barra lateral y a los botones, sin franja vacía encima; en el Mac, el de la ventana; en el
    /// iPhone, el título grande de siempre, que se pliega al desplazar. Va en cada pantalla: las que se abren encima no
    /// heredan el modo.
    func headerTitle() -> some View {
        modifier(HeaderTitle())
    }

    /// Título de una ficha (cliente, proveedor): su nombre, pequeño en la barra, y en el Mac la sección debajo, como
    /// las migas de los tableros («Clientes › Hotel Mirador»). Sin título, el botón de volver decía «Chirogra».
    func recordTitle(_ name: String, section: String) -> some View {
        #if os(macOS)
        navigationTitle(name).navigationSubtitle(section)
        #else
        navigationTitle(name).inlineTitle()
        #endif
    }

    @ViewBuilder
    func inlineTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

// MARK: - Botones

/// Botón principal («Enviar factura», «Registrar $…», «Continuar»): la cápsula de vidrio del sistema (`.glass`) SIN
/// relleno de marca, con el texto en `ink` y semibold, a todo el ancho. Decisión del usuario (2-nov): el canvas lo
/// rellena de Tinta, pero se queda en vidrio sin relleno, como en `f21e0bf`. Se distingue del secundario por el
/// vidrio y el peso del texto.
struct PrimaryButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(configuration)
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .buttonSizing(.flexible)
            .fontWeight(.semibold)
            .tint(Palette.ink)
    }
}

/// Igual que el principal pero del ancho de su texto (estado vacío: «Importar mi banco», «Crear tu primera factura»).
struct CompactPrimaryButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(configuration)
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .fontWeight(.semibold)
            .tint(Palette.ink)
    }
}

/// Botón secundario y destructivo del canvas («Vista previa», «Excluir»): en iPhone e iPad, cápsula con el relleno
/// del sistema (`--fill`) y el texto semibold en Tinta, o en rojo si es destructivo; en el Mac, el botón con borde
/// del sistema (canvas `.pb`).
struct SecondaryButtonStyle: PrimitiveButtonStyle {
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        let button = Button(role: destructive ? .destructive : configuration.role) { configuration.trigger() } label: {
            configuration.label
        }
        #if os(macOS)
        button
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .buttonSizing(.flexible)
            .foregroundStyle(destructive ? Palette.negative : Palette.ink)
        #else
        button.buttonStyle(FillCapsuleButtonStyle(foreground: destructive ? Palette.negative : Palette.brand))
        #endif
    }
}

/// Cápsula con el relleno del sistema y texto de color: la forma de `SecondaryButtonStyle` en iPhone e iPad.
struct FillCapsuleButtonStyle: ButtonStyle {
    var foreground: Color = Palette.brand
    var fullWidth = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: Metrics.buttonHeight)
            .foregroundStyle(isEnabled ? foreground : Palette.ink2)
            .background(Palette.surface2, in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.55 : 1)
    }
}

extension PrimitiveButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension PrimitiveButtonStyle where Self == CompactPrimaryButtonStyle {
    static var primaryCompact: CompactPrimaryButtonStyle { CompactPrimaryButtonStyle() }
}

extension PrimitiveButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
    static var destructive: SecondaryButtonStyle { SecondaryButtonStyle(destructive: true) }
}

// MARK: - Indicador de paso

/// «2 de 5»; con letra de accesibilidad, «Paso 2 de 5» (o «Página 2 de 5»). El mismo en los recorridos, la bienvenida
/// y el alta, que antes usaban puntos de dos formas distintas (repaso visual, build 56).
struct PasoIndicador: View {
    enum Unidad { case paso, pagina }

    let actual: Int
    let total: Int
    var unidad: Unidad = .paso
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var completo: Text {
        unidad == .paso ? Text("Paso \(actual) de \(total)") : Text("Página \(actual) de \(total)")
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                completo
                    .font(.subheadline).foregroundStyle(Palette.ink2)
            } else {
                Text("\(actual) de \(total)")
                    .font(.subheadline).monospacedDigit().foregroundStyle(Palette.ink2)
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(completo)
    }
}

// MARK: - Estados

/// Punto de color de un estado (canvas: 7 pt, 6 en el Mac), siempre junto a un texto.
struct StatusDot: View {
    let color: Color
    #if os(macOS)
    private let side: CGFloat = 6
    #else
    private let side: CGFloat = 7
    #endif

    var body: some View {
        Circle().fill(color).frame(width: side, height: side).accessibilityHidden(true)
    }
}

/// Estado de un documento como en el canvas: un punto del color del sistema y el texto en su color accesible
/// («● Vencida · 8 días»), sin cápsula. `compact` es el de las filas (`.footnote`); el otro, el de una ficha
/// (`.subheadline` semibold).
struct StatusChip: View {
    let text: String
    let foreground: Color
    var compact = false
    /// Color del punto (por defecto, el del texto).
    var dot: Color? = nil

    var body: some View {
        HStack(spacing: compact ? 5 : 6) {
            StatusDot(color: dot ?? foreground)
            Text(text).lineLimit(1)
        }
        .font(font)
        .foregroundStyle(foreground)
    }

    private var font: Font {
        #if os(macOS)
        compact ? .subheadline : .body
        #else
        compact ? .footnote : .subheadline.weight(.semibold)
        #endif
    }
}

extension Invoice {
    /// Nombre del estado, igual que en su chip («Vencida», «Pago parcial»…).
    var statusTitle: String {
        if daysOverdue() != nil { return String(localized: "Vencida") }
        return switch status {
        case .draft: String(localized: "Borrador")
        case .sent: sentStatusTitle
        case .partiallyPaid: String(localized: "Pago parcial")
        case .paid: String(localized: "Pagada")
        case .void: String(localized: "Anulada")
        }
    }
}

extension Invoice {
    /// Estado `.sent`: «Enviada» solo si se mandó desde la app (hay un envío anotado); si no, «Emitida». Antes salía
    /// «Enviada» nada más emitirla, aunque nunca se hubiera mandado (recorrido «cliente nuevo», 5-nov).
    var sentStatusTitle: String {
        lastSentDate == nil ? String(localized: "Emitida") : String(localized: "Enviada")
    }
}

extension StatusChip {
    /// Estados de factura del canvas (`Ventas`): Borrador (gris), Emitida o Enviada (azul), Pago parcial (naranja),
    /// Vencida · N días (rojo), Pagada (verde) y Anulada (gris).
    init(invoice: Invoice, compact: Bool = true) {
        if let days = invoice.daysOverdue() {
            self.init(text: String(localized: "Vencida · \(days) días"), foreground: Palette.negative,
                      compact: compact, dot: Palette.red)
            return
        }
        switch invoice.status {
        case .draft: self.init(text: String(localized: "Borrador"), foreground: Palette.ink2, compact: compact, dot: Palette.gray)
        case .sent: self.init(text: invoice.sentStatusTitle, foreground: Palette.ink2, compact: compact, dot: Palette.blue)
        case .partiallyPaid: self.init(text: String(localized: "Pago parcial"), foreground: Palette.warning, compact: compact, dot: Palette.orange)
        case .paid: self.init(text: String(localized: "Pagada"), foreground: Palette.positive, compact: compact, dot: Palette.green)
        case .void: self.init(text: String(localized: "Anulada"), foreground: Palette.ink2, compact: compact, dot: Palette.gray)
        }
    }

    init(bill: Bill, compact: Bool = true) {
        switch bill.status {
        case .open: self.init(text: String(localized: "Por pagar"), foreground: Palette.ink2, compact: compact, dot: Palette.blue)
        case .partiallyPaid: self.init(text: String(localized: "Pago parcial"), foreground: Palette.warning, compact: compact, dot: Palette.orange)
        case .paid: self.init(text: String(localized: "Pagada"), foreground: Palette.positive, compact: compact, dot: Palette.green)
        case .void: self.init(text: String(localized: "Anulada"), foreground: Palette.ink2, compact: compact, dot: Palette.gray)
        }
    }
}

// MARK: - Filtros

/// Filtro de una opción entre varias (canvas `Gastos`, `iPadVentas`, `ReportePyG`): el control segmentado del sistema
/// si caben (hasta cuatro opciones y sin texto de accesibilidad); si no, un menú desplegable con la opción elegida.
struct FilterPicker<Option: Hashable>: View {
    let title: String
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    var count: ((Option) -> Int)? = nil
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if options.count <= 4 && !dynamicTypeSize.isAccessibilitySize {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.self) { Text(label($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } else {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.self) { option in
                    if let count { Text("\(label(option)) (\(count(option)))").tag(option) } else { Text(label(option)).tag(option) }
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
        }
    }
}

/// Filtro de una lista en la barra, como en Mail (canvas `Ventas`): el botón de filtro del sistema, en Tinta cuando
/// hay un filtro puesto, con un menú de opciones y su cuenta. La primera opción es «sin filtro».
struct FilterMenu<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    var count: ((Option) -> Int)? = nil

    private var isFiltering: Bool { selection != options.first }

    var body: some View {
        Menu {
            Picker(String(localized: "Filtrar"), selection: $selection) {
                ForEach(options, id: \.self) { option in
                    if let count { Text(label(option)).badge(count(option)).tag(option) } else { Text(label(option)).tag(option) }
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label(String(localized: "Filtrar"), systemImage: isFiltering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .tint(isFiltering ? Palette.brand : Palette.ink)
        .accessibilityValue(label(selection))
    }
}

// MARK: - Piezas de lista

extension View {
    /// Cebra de las tablas (canvas: filas impares en `--row2`, `Palette.surface`). En el Mac siempre; en iPhone e iPad
    /// las filas van lisas salvo con `onIOS` (las tablas de Inicio del iPad, que la llevan como el Mac).
    @ViewBuilder
    func zebra(_ index: Int, onIOS: Bool = false) -> some View {
        #if os(macOS)
        background(index.isMultiple(of: 2) ? Color.clear : Palette.surface)
        #else
        if onIOS { background(index.isMultiple(of: 2) ? Color.clear : Palette.surface) } else { self }
        #endif
    }
}

/// Grupo de filas de la lista agrupada (canvas `Home`, `Reportes`, `Impuestos`): una celda de radio 24 con separadores
/// sangrados desde el texto (`dividerInset`: 16 pt, o más si la fila lleva icono). Con `macBorder`, en el Mac un
/// filete de 0,5 pt alrededor (Reportes).
struct RowGroup<Content: View>: View {
    var dividerInset: CGFloat = 16
    var macBorder = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows.indices, id: \.self) { index in
                    if index > 0 { Divider().padding(.leading, dividerInset) }
                    rows[index]
                }
            }
        }
        .frame(maxWidth: .infinity)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        #if os(macOS)
        .overlay {
            if macBorder {
                RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous).strokeBorder(Palette.separator, lineWidth: 0.5)
            }
        }
        #endif
    }
}

/// Monograma de cliente o proveedor, como en Contactos: iniciales blancas en un círculo con el degradado gris del
/// sistema (canvas `Clientes`, `FacturaNueva`).
struct InitialsTile: View {
    let text: String

    var body: some View {
        Monogram(initials: text, side: Metrics.avatar, fontScale: 0.38, relativeTo: .subheadline)
    }
}

/// Monograma como en Contactos: iniciales blancas en un círculo con el degradado gris del sistema. Crece con la letra
/// de Accesibilidad (según `relativeTo`), con un tope opcional (`maxScale`: la empresa, 1,6×). Las filas de las
/// tablas del Mac lo usan de 18–20 pt, los inspectores de 40–48 y la ficha del proveedor de 48.
struct Monogram: View {
    let initials: String
    let side: CGFloat
    /// Tamaño de las iniciales respecto al círculo.
    var fontScale: CGFloat = 0.42
    var maxScale: CGFloat = .infinity
    @ScaledMetric private var scale: CGFloat

    init(initials: String, side: CGFloat, fontScale: CGFloat = 0.42, relativeTo textStyle: Font.TextStyle = .body,
         maxScale: CGFloat = .infinity) {
        self.initials = initials
        self.side = side
        self.fontScale = fontScale
        self.maxScale = maxScale
        _scale = ScaledMetric(wrappedValue: 1, relativeTo: textStyle)
    }

    var body: some View {
        let size = side * min(scale, maxScale)
        Text(initials)
            .font(.system(size: size * fontScale, weight: .semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(width: size, height: size)
            .foregroundStyle(.white)
            .background(Palette.monogram, in: Circle())
            .accessibilityHidden(true)
    }
}

/// Icono de fila como en Ajustes (canvas `Mas`, `Gastos`, `Home` · Cuentas): símbolo blanco en un cuadrado redondeado
/// relleno de color (30 pt, radio 8; 22 pt en el Mac). `foreground` es el color del cuadrado: un color del sistema
/// (`Palette.blue`, `.orange`…) o el de un estado.
struct IconTile: View {
    let systemImage: String
    var foreground: Color = Palette.brand
    /// El color del símbolo: blanco, salvo en los cuadros de relleno gris (1.5: las cuentas del banco en «Elige las
    /// cuentas», con el símbolo en tinta).
    var symbol: Color = .white
    @ScaledMetric(relativeTo: .body) private var side = Metrics.iconTile

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: side * 0.55, weight: .medium))
            .frame(width: side, height: side)
            .foregroundStyle(symbol)
            // Tinta oscura bajo el blanco: con la de texto (#9A9EFF en oscuro) el símbolo no se leía.
            .background(foreground == Palette.brand ? Palette.brandFill : foreground,
                        in: RoundedRectangle(cornerRadius: side * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Fecha de vencimiento como hoja de calendario (canvas `Home` · Por pagar): mes en rojo y día debajo.
struct DateTile: View {
    let date: Date
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 38

    var body: some View {
        VStack(spacing: 0) {
            Text(date.shortMonth).textCase(.uppercase).font(.system(size: width * 0.24, weight: .bold)).foregroundStyle(Palette.red)
            Text(date.formatted(.appDateTime.day())).font(.system(size: width * 0.45, weight: .semibold)).foregroundStyle(Palette.ink)
        }
        .monospacedDigit()
        .frame(width: width, height: width * 40 / 38)
        .background(Palette.surface2, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Fila de lista del canvas: icono o monograma, título (`.body`), subtítulo (`.footnote`, gris) e importe con el estado
/// debajo. El chevron lo pone la lista cuando la fila abre algo. Con tamaños de accesibilidad icono, texto e importe
/// van en columna.
struct LedgerRow<Leading: View, Trailing: View>: View {
    let title: String
    let subtitle: String
    /// Líneas del subtítulo: 2 para correos, que recortados por el medio no se leían.
    var subtitleLines = 1
    /// Líneas del título: 2 para nombres de cuenta con sus últimos dígitos («Cuenta corriente ••4821»).
    var titleLines = 1
    /// En el iPad, el subtítulo en la misma línea si cabe (`TituloConDetalle`): historiales de los detalles.
    var subtitleInline = false
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // Todo en columna: el icono crece con el texto y, a su lado, partía el nombre en sílabas.
                VStack(alignment: .leading, spacing: 6) {
                    leading
                    texts
                    trailing
                }
            } else {
                HStack(spacing: 12) {
                    leading
                    texts.layoutPriority(1)
                    Spacer(minLength: 8)
                    trailing.fixedSize()
                }
            }
        }
        // La lista ya pone su margen: con él la fila mide unos 60 pt, como en el canvas.
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// Una línea por dato, como en el canvas («F-1047 · vence 12 nov»). Si no cabe, el subtítulo se encoge un poco
    /// antes de recortarse por el medio, así no se pierde el vencimiento del final. Con tamaños de accesibilidad
    /// se permiten varias líneas.
    @ViewBuilder
    private var texts: some View {
        if subtitleInline {
            TituloConDetalle(title: title, detail: subtitle, detailFont: Self.subtitleFont)
        } else {
            stackedTexts
        }
    }

    private var stackedTexts: some View {
        let lines = dynamicTypeSize.isAccessibilitySize ? nil : 1 as Int?
        return VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.body).foregroundStyle(Palette.ink).lineLimit(lines.map { _ in titleLines })
            Text(subtitle).font(Self.subtitleFont).foregroundStyle(Palette.ink2)
                .lineLimit(lines.map { _ in subtitleLines })
                .minimumScaleFactor(0.85)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: lines == nil)
        }
    }

    #if os(macOS)
    static var subtitleFont: Font { .subheadline }
    #else
    static var subtitleFont: Font { .footnote }
    #endif
}

/// Texto a la izquierda y valor a la derecha; con tamaños de accesibilidad, uno debajo del otro,
/// para que ni las palabras ni las cifras se partan en varias líneas.
struct AdaptiveRow<Leading: View, Trailing: View>: View {
    var alignment: VerticalAlignment = .center
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                leading
                trailing
            }
        } else {
            HStack(alignment: alignment) {
                leading
                Spacer(minLength: 8)
                trailing
            }
        }
    }
}

extension DynamicTypeSize {
    /// Alineación de la columna de importe de una `LedgerRow`: a la derecha, o a la izquierda cuando la fila va en columna.
    var amountAlignment: HorizontalAlignment { isAccessibilitySize ? .leading : .trailing }
}

/// Encabezado de sección de una lista agrupada, como en Ajustes de iOS 26: `.footnote` gris en tipo oración
/// («Registrar pago», «Actividad»); en el Mac, 11 pt semibold (cabecera de inspector).
struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.label)
            .foregroundStyle(Palette.ink2)
            // Sin mayúsculas: las listas agrupadas del sistema las ponían por defecto.
            .textCase(nil)
    }
}

extension Section where Parent == SectionLabel, Footer == EmptyView, Content: View {
    /// Sección de lista con el encabezado del canvas.
    init(title: LocalizedStringResource, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SectionLabel(text: String(localized: title)) }
    }

    /// Igual, para títulos que vienen de los datos (tipo de cuenta, agencia).
    init(heading: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SectionLabel(text: heading) }
    }
}

/// Título de un grupo fuera de una lista (canvas `Home`: «Ingresos y gastos», «Por cobrar · Ver todo»): `.title3` bold
/// con un enlace opcional en Tinta a la derecha. Con el margen de la tarjeta, para alinearse con su contenido.
struct SectionHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).font(.cardTitle).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing.font(.body).tint(Palette.brand)
        }
        .padding(.horizontal, Metrics.cardPadding)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.init(title: title) { EmptyView() }
    }
}

/// Fila «etiqueta · valor» con el valor en gris secundario, como las filas del sistema y del canvas («Número F-1049»).
/// Los selectores de menú y los interruptores de los formularios también pasan por este estilo, así que nunca se
/// recorta nada: si etiqueta y valor no caben en una línea, el valor baja a la siguiente (siempre, con tamaños de
/// accesibilidad).
struct InkValueLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: LabeledContentStyleConfiguration
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize

        var body: some View {
            if dynamicTypeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    // Centrado: los interruptores y selectores no tienen línea base.
                    HStack(alignment: .center, spacing: 12) {
                        configuration.label.fixedSize()
                        Spacer(minLength: 0)
                        configuration.content.foregroundStyle(Palette.ink2).fixedSize()
                    }
                    stacked
                }
            }
        }

        private var stacked: some View {
            VStack(alignment: .leading, spacing: 4) {
                configuration.label
                configuration.content.foregroundStyle(Palette.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension View {
    /// Para un `LabeledContent` cuyo valor es un campo de texto (`TextField`, `MoneyField`): en iOS, el estilo del
    /// sistema. El de la app (`InkValueLabeledContentStyle`) deja el valor en `fixedSize`, y el campo medía lo que su
    /// guía («$0.00»): tocar el resto de la fila no le daba el foco (QA de la 1.2, 11-nov; ver también
    /// `labeledField`). En el Mac los formularios ya usan el estilo del sistema.
    @ViewBuilder
    func fieldRow() -> some View {
        #if os(iOS)
        labeledContentStyle(.automatic)
        #else
        self
        #endif
    }
}

/// Acciones fijas abajo (canvas `FacturaNueva`, `FacturaEnviar`): una barra de vidrio que flota sobre el contenido,
/// con los botones uno al lado del otro; con tamaños de accesibilidad, uno debajo del otro.
struct BottomActionBar<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout { content }
            .padding(8)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Metrics.buttonHeight / 2 + 8, style: .continuous))
            .padding(.horizontal, Metrics.gutter)
            .padding(.top, 8)
            .padding(.bottom, 8)
    }
}

extension View {
    /// Fija `BottomActionBar` sobre el borde inferior, con el efecto de borde del sistema: los botones no se van con
    /// el scroll.
    func bottomActionBar<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        safeAreaBar(edge: .bottom, spacing: 0) { BottomActionBar(content: content) }
    }
}

// MARK: - Fichas (canvas `ClienteFicha`, `ProveedorFicha`)

/// Cabecera de ficha, como en Contactos: monograma grande (84 pt; 64 en el Mac), nombre en `.title` bold y detalle
/// gris, centrados.
struct ProfileHeader: View {
    let initials: String
    let name: String
    let detail: String
    #if os(macOS)
    @ScaledMetric(relativeTo: .title) private var side: CGFloat = 64
    #else
    @ScaledMetric(relativeTo: .title) private var side: CGFloat = 84
    #endif

    var body: some View {
        VStack(spacing: 4) {
            Text(initials)
                .font(.system(size: side * 0.4, weight: .semibold))
                .frame(width: side, height: side)
                .foregroundStyle(.white)
                .background(Palette.monogram, in: Circle())
                .accessibilityHidden(true)
            Text(name).font(.title.weight(.bold)).foregroundStyle(Palette.ink).lineLimit(2).minimumScaleFactor(0.8)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
            Text(detail).font(.subheadline).foregroundStyle(Palette.ink2)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

/// Acción de la ficha (Llamar, Mensaje, Correo, Factura): círculo de vidrio con el símbolo en Tinta y el nombre debajo.
struct ProfileAction: View {
    let title: String
    let systemImage: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    #if os(macOS)
    @ScaledMetric(relativeTo: .title3) private var side: CGFloat = 40
    #else
    @ScaledMetric(relativeTo: .title3) private var side: CGFloat = 54
    #endif

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .foregroundStyle(isEnabled ? Palette.brand : Palette.ink2)
                    .frame(width: side, height: side)
                    .glassEffect(.regular.interactive(isEnabled), in: Circle())
                    .accessibilityHidden(true)
                Text(title).font(.caption).foregroundStyle(isEnabled ? Palette.ink : Palette.ink2)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: Metrics.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Acción rápida de Inicio (canvas `Home`: Factura · Gasto · Escanear · Cliente): círculo de 58 pt con el símbolo en
/// Tinta y el nombre debajo; la destacada, rellena de Tinta con el símbolo blanco.
struct QuickAction: View {
    let title: String
    let systemImage: String
    var prominent = false
    let action: () -> Void
    @ScaledMetric(relativeTo: .title3) private var side: CGFloat = 58

    var body: some View {
        Button { SubscriptionStore.shared.whenWritable(action) } label: {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(prominent ? Palette.onBrandFill : Palette.brand)
                    .frame(width: side, height: side)
                    .background(prominent ? Palette.brandFill : Palette.surface, in: Circle())
                    .accessibilityHidden(true)
                Text(title).font(.caption).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Botón de la cabecera (§7.4, decisión del usuario; canvas: botones de vidrio con el símbolo en `label`): el vidrio
    /// que la barra del sistema ya pone a sus ítems, con el texto en tinta y no en el color de marca.
    func headerButton() -> some View {
        tint(Palette.ink)
    }
}

private struct HeaderTitle: ViewModifier {
    #if os(iOS)
    // El del sistema y no `LayoutSizeClass`: también con la columna estrecha del iPad el título va en la barra.
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    func body(content: Content) -> some View {
        #if os(iOS)
        content.toolbarTitleDisplayMode(sizeClass == .regular ? .inlineLarge : .automatic)
        #else
        // En el Mac, el título de la ventana, con el tamaño que le da el sistema (`.inlineLarge` no lo agranda), en la
        // fila de las acciones y una sola vez: ya no se repite en grande en el contenido.
        content
        #endif
    }
}

/// «+» de la barra: solo el símbolo, en tinta, dentro del vidrio de la barra (canvas `Ventas`, `Gastos`).
struct AddButton: View {
    let title: LocalizedStringResource
    let action: () -> Void

    var body: some View {
        Button { SubscriptionStore.shared.whenWritable(action) } label: {
            Label(String(localized: title), systemImage: "plus").labelStyle(.iconOnly)
        }
        .headerButton()
    }
}

/// Cifra clave de iPad y Mac (canvas `MacInicio`, `MacVentas`): etiqueta, importe y pie.
struct KPIItem: Identifiable {
    let title: String
    let value: String
    var foot: String? = nil
    var footColor: Color = Palette.ink2
    /// Color de la cifra (Inicio: ingresos en verde, gastos en rojo, ganancia en el de la marca).
    var valueColor: Color = Palette.ink
    var id: String { title }
}

/// Rejilla de cifras clave a todo el ancho, como `auto-fit minmax(…, 1fr)` del canvas: todas en una fila si caben
/// al ancho mínimo; si no, cuatro tarjetas van en 2×2 (nunca 3 + 1 sola). `large` usa las medidas de `MacInicio`.
struct KPIGrid: View {
    let items: [KPIItem]
    var large = false
    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .title2) private var minimumWidth: CGFloat = 160

    private var spacing: CGFloat { 12 }

    /// Cifra de las tarjetas: 24 pt en iPad y Mac (`iPadInicio`, `MacInicio`).
    private static let largeAmount: CGFloat = 24

    #if os(macOS)
    private static let titleFont = Font.subheadline.weight(.semibold)
    private static let footFont = Font.subheadline
    #else
    private static let titleFont = Font.footnote
    private static let footFont = Font.footnote
    #endif

    private var columns: Int {
        let available = width + spacing
        let minimum = (large ? minimumWidth * 1.2 : minimumWidth) + spacing
        if available >= CGFloat(items.count) * minimum { return items.count }
        if items.count == 4 { return 2 }
        return max(1, min(items.count, Int(available / minimum)))
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns), spacing: spacing) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(Self.titleFont).foregroundStyle(Palette.ink2).lineLimit(1)
                    Text(item.value).font(.amount(large ? Self.largeAmount : 22)).minimumScaleFactor(0.6).lineLimit(1)
                        .foregroundStyle(item.valueColor)
                    // Siempre una línea de pie, aunque esté vacía, para que todas las tarjetas midan lo mismo.
                    Text(item.foot ?? " ").font(Self.footFont).lineLimit(1)
                        .foregroundStyle(item.footColor)
                }
                .card(padding: 14)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.title)
                .accessibilityValue([item.value, item.foot].compactMap { $0 }.joined(separator: ", "))
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// Notas de variación de un resumen de cifras (canvas `Home`: Ingresos · Gastos · Ganancia, «▲ 12%»). La vista de
/// la cifra ya no existe (Inicio dibuja la suya); queda la lectura para VoiceOver.
enum KPITile {
    /// Las flechas de variación se leen como palabras («sube», «baja»), no como símbolos.
    static func spoken(_ note: String) -> String {
        note.replacingOccurrences(of: "↑", with: String(localized: "sube")).replacingOccurrences(of: "↓", with: String(localized: "baja"))
            .replacingOccurrences(of: "▲", with: String(localized: "sube")).replacingOccurrences(of: "▼", with: String(localized: "baja"))
    }
}

/// Estado vacío o sin resultados: el del sistema (`ContentUnavailableView`, canvas `EstadoVacio`), con una acción
/// opcional en el botón principal compacto.
struct EmptyStateView: View {
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(message)
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.primaryCompact)
            }
        }
        // En el detalle ancho del iPad, el texto en una columna que se lee de un vistazo.
        .frame(maxWidth: 560)
    }
}

extension EmptyStateView {
    /// La primera vez que una sección está vacía: qué es, para qué te sirve y el botón para empezar (`EmptyGuide`).
    /// Sin `action`, sin botón (p. ej. si el «+» abre algo que esta vista no puede abrir).
    init(guide: EmptyGuide, action: (() -> Void)? = nil) {
        var guarded: (() -> Void)?
        if let action { guarded = { SubscriptionStore.shared.whenWritable(action) } }
        self.init(systemImage: guide.systemImage, title: guide.title, message: guide.message,
                  actionTitle: action == nil ? nil : guide.actionTitle, action: guarded)
    }
}

/// Textos de las secciones vacías (build 4: «la app no te explica a simple vista lo que tienes que hacer»). Los usan
/// el iPhone (`EmptyStateView(guide:)`), la columna de detalle del iPad (`MasterPlaceholder`) y las tablas del Mac
/// (`MacTableEmpty(guide:)`), para que digan lo mismo en los tres. De tú, sin jerga: qué es la sección en una frase y
/// para qué te sirve en otra.
enum EmptyGuide: CaseIterable {
    case invoices, customers, estimates, expenses, recurring, vendors, bills, banking, journal

    var systemImage: String {
        switch self {
        case .invoices: "doc.text"
        case .customers: "person.2"
        case .estimates: "list.clipboard"
        case .expenses: "wallet.bifold"
        case .recurring: "arrow.trianglehead.2.clockwise"
        case .vendors: "shippingbox"
        case .bills: "doc.text"
        case .banking: "building.columns"
        case .journal: "doc.plaintext"
        }
    }

    var title: String {
        switch self {
        case .invoices: String(localized: "Aún no tienes facturas")
        case .customers: String(localized: "Aún no tienes clientes")
        case .estimates: String(localized: "Aún no tienes estimados")
        case .expenses: String(localized: "Aún no tienes gastos")
        case .recurring: String(localized: "Aún no tienes recurrentes")
        case .vendors: String(localized: "Aún no tienes proveedores")
        case .bills: String(localized: "Aún no tienes facturas por pagar")
        case .banking: String(localized: "Aún no tienes cuentas de banco")
        case .journal: String(localized: "Aún no hay asientos")
        }
    }

    /// Qué es la sección.
    var what: String {
        switch self {
        case .invoices: String(localized: "Una factura es lo que le mandas a tu cliente para cobrarle un trabajo o una venta.")
        case .customers: String(localized: "Aquí guardas a las personas y empresas a las que les vendes.")
        case .estimates: String(localized: "Un estimado es un presupuesto: le dices al cliente cuánto costará antes de empezar.")
        case .expenses: String(localized: "Aquí anotas lo que pagas para el negocio: materiales, renta, gasolina, software…")
        case .recurring: String(localized: "Una recurrente es un gasto que se repite: la renta, el seguro, una suscripción.")
        case .vendors: String(localized: "Tus proveedores son quienes te venden a ti: la tienda de materiales, el casero, tu contador.")
        case .bills: String(localized: "Aquí van las facturas que te mandan tus proveedores y que pagarás más adelante.")
        case .banking: String(localized: "Aquí ves el dinero de cada cuenta del negocio: el banco, el ahorro y la tarjeta.")
        case .journal: String(localized: "Un asiento es el registro contable de un movimiento. Chirogra los hace solo cuando facturas, cobras o anotas un gasto.")
        }
    }

    /// Para qué te sirve.
    var why: String {
        switch self {
        case .invoices: String(localized: "Chirogra te avisa cuando vence y anota el cobro cuando te pagan.")
        case .customers: String(localized: "Con sus datos guardados, facturar es elegir un nombre, y ves de un vistazo quién te debe.")
        case .estimates: String(localized: "Cuando lo acepte, lo conviertes en factura sin volver a escribir nada.")
        case .expenses: String(localized: "Así sabes cuánto ganas de verdad y tienes los recibos a mano para los impuestos.")
        case .recurring: String(localized: "Chirogra la registra por ti cada vez que toca; tú solo la revisas.")
        case .vendors: String(localized: "Con ellos guardados, anotar un gasto es más rápido y sabes cuánto le pagas a cada uno (también para el 1099).")
        case .bills: String(localized: "Chirogra te dice qué vence y cuándo, para que no se te pase ninguna.")
        case .banking: String(localized: "El saldo sale de lo que registras: cobros, gastos y pagos.")
        case .journal: String(localized: "Solo necesitas uno a mano para cosas como poner dinero de tu bolsillo en el negocio.")
        }
    }

    var message: String { "\(what) \(why)" }

    /// El botón para empezar.
    var actionTitle: String {
        switch self {
        case .invoices: String(localized: "Crear mi primera factura")
        case .customers: String(localized: "Añadir mi primer cliente")
        case .estimates: String(localized: "Crear mi primer estimado")
        case .expenses: String(localized: "Anotar mi primer gasto")
        case .recurring: String(localized: "Crear una recurrente")
        case .vendors: String(localized: "Añadir mi primer proveedor")
        case .bills: String(localized: "Anotar una factura por pagar")
        case .banking: String(localized: "Añadir una cuenta")
        case .journal: String(localized: "Registrar un movimiento")
        }
    }
}

// MARK: - Ayuda de palabras

/// Palabras de contabilidad que no todo el mundo conoce, con su explicación en una o dos frases llanas (`TermHelp`).
enum Jargon: CaseIterable {
    case debitCredit, taxable, ownersEquity, combinedRate, bookBalance
    /// Base caja o devengado de los reportes (fase 2, `Reports/ReportBasis.swift`).
    case accountingBasis

    var term: String {
        switch self {
        case .debitCredit: String(localized: "Débito y crédito")
        case .taxable: String(localized: "Gravable")
        case .ownersEquity: String(localized: "Capital del dueño")
        case .combinedRate: String(localized: "Tasa combinada")
        case .bookBalance: String(localized: "Saldo en libros")
        case .accountingBasis: String(localized: "Base caja o devengado")
        }
    }

    #if DEBUG
    var qaKey: String {
        switch self {
        case .debitCredit: "debitoCredito"
        case .taxable: "gravable"
        case .ownersEquity: "capital"
        case .combinedRate: "combinada"
        case .bookBalance: "saldo"
        case .accountingBasis: "base"
        }
    }
    #endif

    var explanation: String {
        switch self {
        case .debitCredit:
            String(localized: "Cada movimiento se anota dos veces: el débito es a dónde va el dinero y el crédito, de dónde sale. Por eso los dos totales tienen que ser iguales.")
        case .taxable:
            String(localized: "Gravable quiere decir que esa línea paga sales tax. Márcala «sin impuesto» si lo que vendes está exento, como algunos servicios.")
        case .ownersEquity:
            String(localized: "Es el dinero que tú has puesto en el negocio. No es un ingreso: es tuyo, y por eso no paga impuestos como una venta.")
        case .combinedRate:
            String(localized: "La suma de las tasas que cobras juntas en una venta: la del estado, la del condado y la de la ciudad.")
        case .bookBalance:
            String(localized: "Lo que hay en la cuenta según lo que has registrado en Chirogra. Puede no ser igual al banco si falta algún movimiento por anotar.")
        case .accountingBasis:
            String(localized: "Devengado: la venta cuenta al facturarla y el gasto al recibir la factura, aunque aún no se cobre ni se pague. Caja: solo cuenta lo que ya entró o salió del banco. Muchos negocios pequeños declaran en caja; pregúntale a tu contador cuál usas.")
        }
    }
}

/// Botón ⓘ junto a una palabra difícil: al tocarlo, un globo con la explicación (`Jargon`). En el iPhone también es
/// un globo, no una hoja. VoiceOver lo lee como «Qué es <palabra>», botón.
struct TermHelp: View {
    let jargon: Jargon
    /// Con la palabra junto al ⓘ («ⓘ Tasa combinada»), para ponerlo donde la palabra no está escrita.
    var showsTerm = false
    @State private var showing = false
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 300

    init(_ jargon: Jargon, showsTerm: Bool = false) {
        self.jargon = jargon
        self.showsTerm = showsTerm
    }

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 4) {
                Image(systemName: "info.circle")
                if showsTerm { Text(jargon.term).font(.footnote) }
            }
            .foregroundStyle(Palette.brand)
            #if os(iOS)
            .frame(minWidth: Metrics.target, minHeight: Metrics.target)
            #else
            .frame(minWidth: 18, minHeight: 18)
            #endif
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Qué es «\(jargon.term)»"))
        .help(jargon.explanation)
        #if DEBUG
        // `-qa.ayuda debitoCredito|gravable|capital|combinada|saldo` (solo Debug): abre ese ⓘ al aparecer (capturas).
        .task {
            if UserDefaults.standard.string(forKey: "qa.ayuda") == jargon.qaKey {
                try? await Task.sleep(for: .seconds(1))
                showing = true
            }
        }
        #endif
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 6) {
                Text(jargon.term).font(.headline).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                Text(jargon.explanation).font(.subheadline).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(width: width, alignment: .leading)
            #if os(iOS)
            .presentationCompactAdaptation(.popover)
            #endif
        }
    }
}

/// Logotipo de Chirogra: el icono de la app (`App/AppIcon.icon`) en pequeño, los tres bloques de la ecuación contable
/// sobre azul marino con su sombra (`LogoGlyph`, icono «Ecuación» del 27-nov; antes, los lápices en χ con la ρ).
struct LogoMark: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).fill(Palette.logoFill)
            ZStack {
                ForEach(LogoGlyph.Part.allCases, id: \.self) { part in
                    LogoGlyph(part: part).fill(part.color)
                }
            }
            .compositingGroup()
            .shadow(color: .black.opacity(0.4), radius: Self.shadowRadius(size: size), y: size * 36 / 1024)
            // El brillo de arriba del icono: blanco al 20 % que se apaga a media altura.
            LinearGradient(stops: [.init(color: .white.opacity(0.2), location: 0), .init(color: .white.opacity(0), location: 0.45)],
                           startPoint: .top, endPoint: .bottom)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel("Chirogra")
    }

    /// La sombra de los bloques (`feGaussianBlur` de 35 y 36 hacia abajo en los SVG), que en tamaños chicos no se note.
    static func shadowRadius(size: CGFloat) -> CGFloat { size * 30 / 1024 }

    /// Filo con que la bienvenida dibuja los bloques antes de rellenarlos, sin bajar de 1.5 pt.
    static func glyphLineWidth(size: CGFloat) -> CGFloat { max(size * 6.2 / 1024, 1.5) }
}

// MARK: - Campos

/// Campo de importe en dólares enlazado a centavos.
///
/// Mientras se escribe enseña solo el número («10,99»); al salir, con la moneda («10,99 US$», «$10.99»). Antes el texto
/// llevaba la moneda también al editar y lo tecleado se pegaba detrás del símbolo: «10,99 US$80» no se entendía y el
/// importe se quedaba en el de antes (Yurii S., Beta Family, build 54, formato de Ucrania; en EE. UU. salía
/// «$10.9980»). Con cero el campo va vacío y la moneda es solo la guía (2-nov).
struct MoneyField: View {
    let title: String
    @Binding var minorUnits: Int64
    /// Guía del campo vacío; por defecto «$0.00». La línea de la factura pone «Precio» para no confundirlo con el importe.
    var prompt: String? = nil

    @Environment(\.locale) private var locale
    @FocusState private var editing: Bool
    /// Lo que se va escribiendo; fuera de la edición el texto sale del importe (así se ve al momento lo que cambie desde
    /// fuera: escaneo de recibo, «Total de la línea»…). Sin `onAppear`: con él, las pruebas de pantalla con
    /// `ImageRenderer` se caían al soltar la vista.
    @State private var draft = ""

    var body: some View {
        TextField(title, text: text, prompt: Text(prompt ?? Int64(0).money))
            // El título como etiqueta: sin ella VoiceOver solo leía la guía («$0.00») y no qué importe era (QA Hudson, H22).
            .accessibilityLabel(Text(title))
            .monospacedDigit()
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
            .focused($editing)
            .onChange(of: editing) { _, now in draft = now ? Self.text(minorUnits, editing: true, locale: locale) : "" }
    }

    private var text: Binding<String> {
        Binding(
            get: { editing ? draft : Self.text(minorUnits, editing: false, locale: locale) },
            set: { new in
                guard editing else { return }
                draft = new
                if let value = Self.minorUnits(from: new, locale: locale), value != minorUnits { minorUnits = value }
            }
        )
    }

    /// Cero → vacío (sale la guía). Editando: «10,99», «50», «-12,5» → «-12,50», sin agrupar miles. Si no, con la moneda.
    nonisolated static func text(_ minorUnits: Int64, editing: Bool, locale: Locale) -> String {
        guard minorUnits != 0 else { return "" }
        let value = Money(minorUnits: minorUnits).decimalValue
        guard editing else { return value.formatted(.currency(code: "USD").locale(locale)) }
        let decimals = minorUnits % 100 == 0 ? 0 : 2
        return value.formatted(.number.grouping(.never).precision(.fractionLength(decimals)).locale(locale))
    }

    /// Lee lo escrito con coma o punto decimal y sin hacer caso de la moneda ni de los separadores de miles.
    /// La coma o el punto es decimal si es el del idioma o si le siguen una o dos cifras al final («10,5» en EE. UU.);
    /// si no, es de miles («1.000» en España, «1,000» en EE. UU.). Vacío → 0; sin cifras → nil (no cambia el importe).
    nonisolated static func minorUnits(from text: String, locale: Locale) -> Int64? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return 0 }
        let negative = trimmed.contains("-") || trimmed.contains("\u{2212}")
        let localSeparator = Character(locale.decimalSeparator ?? ".")
        // Solo cifras (también las de otros alfabetos, pasadas a 0-9) y separadores.
        let kept: [Character] = trimmed.compactMap { char in
            if let digit = char.wholeNumberValue, (0...9).contains(digit) { return Character(String(digit)) }
            return char == "." || char == "," || char == localSeparator ? char : nil
        }
        guard kept.contains(where: \.isNumber) else { return nil }
        let isSeparator: (Character) -> Bool = { $0 == "." || $0 == "," || $0 == localSeparator }
        var decimalIndex = kept.lastIndex(of: localSeparator)
        if decimalIndex == nil, let last = kept.lastIndex(where: isSeparator) {
            let after = kept.count - last - 1
            if (1...2).contains(after) { decimalIndex = last }
        }
        let integer = kept[..<(decimalIndex ?? kept.endIndex)].filter(\.isNumber)
        let fraction = decimalIndex.map { kept[kept.index(after: $0)...].filter(\.isNumber) } ?? []
        guard let value = Decimal(string: String(integer.isEmpty ? ["0"] : integer) + "." + String(fraction.isEmpty ? ["0"] : fraction),
                                  locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        // Más del tope ($100 mil millones) no cambia el importe: unos ceros de más no se guardan (revisión del 9-dic).
        let minor = Money(decimal: value).minorUnits
        guard Money.isWithinLimit(minor) else { return nil }
        return negative ? -minor : minor
    }
}

/// Selector de cuenta filtrado (p. ej. solo cuentas de dinero o de gasto).
struct AccountPicker: View {
    let title: String
    let accounts: [Account]
    @Binding var selection: UUID?

    var body: some View {
        Picker(title, selection: $selection) {
            Text("Elegir…").tag(UUID?.none)
            ForEach(accounts) { account in
                Text(account.displayName).tag(Optional(account.id))
            }
        }
    }
}

/// Mensaje de error recuperable con texto claro: símbolo y texto en rojo sobre un fondo rojo tenue.
struct ErrorBanner: View {
    let message: String
    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.negative)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.negativeWash, in: RoundedRectangle(cornerRadius: Metrics.fieldRadius, style: .continuous))
    }
}

// MARK: - Lo que falta para guardar

/// «Para guardar, falta: el monto y el proveedor.» Testers de Userbrain (16-nov): con el botón de guardar desactivado
/// no veían por qué no se guardaba. En el gasto y la factura el botón queda activo y, si falta algo, lo dice
/// (`missingFieldsAlert`); en el alta va como línea bajo «Continuar».
enum MissingFields {
    /// Une los campos con comas e «y» en el idioma de la app.
    static func joined(_ fields: [String]) -> String {
        fields.formatted(.list(type: .and).locale(.appText))
    }

    static func toSave(_ fields: [String]) -> String? {
        fields.isEmpty ? nil : String(localized: "Para guardar, falta: \(joined(fields)).")
    }

    static func toContinue(_ fields: [String]) -> String? {
        fields.isEmpty ? nil : String(localized: "Para continuar, falta: \(joined(fields)).")
    }
}

extension View {
    /// Aviso con lo que falta para guardar (`MissingFields`); se cierra con «Aceptar».
    func missingFieldsAlert(_ message: Binding<String?>) -> some View {
        alert("Falta información", isPresented: Binding(get: { message.wrappedValue != nil },
                                                        set: { if !$0 { message.wrappedValue = nil } })) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

// MARK: - Teclado

public extension View {
    /// «Listo» sobre el teclado y cerrar el teclado al desplazar (iOS). El teclado numérico y el decimal no tienen
    /// tecla para cerrarse: sin esto tapan los campos y botones de debajo (recorrido «cliente nuevo», 5-nov).
    /// Ponerlo en el `Form`/`ScrollView` de cada pantalla con campos de importe o porcentaje. En el Mac no hace nada.
    func keyboardDoneButton() -> some View {
        modifier(KeyboardDoneButton())
    }
}

private struct KeyboardDoneButton: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .keyboard) {
                    Button("Listo") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
        #else
        content
        #endif
    }
}
