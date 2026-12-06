import ChirograCore
import ChirograData
import SwiftData
import SwiftUI

/// Alta de empresa (canvas `OnbEmpresa`, `OnbTipo`; `AltaPaso1`, `AltaPaso2` e `iPadAltaPaso1` en iPad y Mac).
/// Paso 1: nombre, idioma de la app, estado y la tasa total que se cobra (con lo que se hará con su sales tax), año
/// fiscal e ID fiscal. Paso 2: tipo
/// de negocio, que decide la plantilla del plan de cuentas. Paso 3 (en el sitio del «Conectar banco» del canvas, que es
/// de la fase 2): con cuánto dinero empieza la cuenta del banco y, opcional, lo que se debe en la tarjeta; se puede
/// saltar y hacerlo después desde los primeros pasos de Inicio.
/// Los tres como formularios agrupados del sistema con un encabezado grande centrado; en iPhone e iPad, una barra de
/// vidrio abajo con los puntos de paso y «Continuar»; en el Mac, el pie de la ventana con «Atrás» y «Continuar».
/// Al crear la empresa se crean también la tasa estatal base como impuesto predeterminado y, si el total es mayor, la
/// parte local sumada en un grupo («Austin, TX» 8.25 %) (`setUpSalesTax`), y el
/// asiento de apertura (`recordOpeningBalances`). El logotipo de la empresa no está en el MVP.
struct OnboardingView: View {
    /// Tipos de negocio del canvas; cada uno usa una de las plantillas de plan de cuentas.
    enum Kind: String, CaseIterable, Identifiable {
        case professional, retail, construction, food, health, freelance
        var id: String { rawValue }

        var title: String {
            switch self {
            case .professional: String(localized: "Servicios profesionales")
            case .retail: String(localized: "Comercio o tienda")
            case .construction: String(localized: "Construcción y oficios")
            case .food: String(localized: "Restaurante y comida")
            case .health: String(localized: "Salud y bienestar")
            case .freelance: String(localized: "Independiente")
            }
        }

        var systemImage: String {
            switch self {
            case .professional: "briefcase.fill"
            case .retail: "storefront.fill"
            case .construction: "hammer.fill"
            case .food: "fork.knife"
            case .health: "heart.fill"
            case .freelance: "person.fill"
            }
        }

        /// Color del icono de la fila (canvas `OnbTipo`).
        var color: Color {
            switch self {
            case .professional: Palette.blue
            case .retail: Palette.green
            case .construction: Palette.orange
            case .food: Palette.red
            case .health: Palette.pink
            case .freelance: Palette.purple
            }
        }

        var sector: BusinessSector {
            switch self {
            case .retail, .food: .retail
            case .construction: .construction
            case .professional, .health, .freelance: .services
            }
        }
    }

    /// «Añadir empresa» (`AddCompanySheet`): crea **otra** empresa (`Bookkeeper.forNewCompany()`), que queda activa,
    /// sin «Probar con datos de ejemplo»; al terminar llama a `onFinish`.
    let addsCompany: Bool
    /// La primera empresa la da de alta un contador (bienvenida: «Los de mis clientes»).
    private var forAccountant: Bool { !addsCompany && WelcomeAudience.current == .accountant }
    let onFinish: (() -> Void)?
    /// «Atrás» del paso 1: vuelve a la bienvenida (`WelcomeView`), donde están los datos de ejemplo y el aviso de iCloud.
    let onBack: (() -> Void)?

    init(addsCompany: Bool = false, onFinish: (() -> Void)? = nil, onBack: (() -> Void)? = nil) {
        self.addsCompany = addsCompany
        self.onFinish = onFinish
        self.onBack = onBack
    }

    @Environment(\.modelContext) private var context
    @State private var step = 1
    @State private var displayName = ""
    @State private var legalName = ""
    @State private var state = ""
    @State private var fiscalStartMonth = 1
    @State private var ein = ""
    @State private var entityType: EntityType = .soleProprietorship
    /// El usuario eligió el tipo de empresa a mano: el nombre ya no lo cambia.
    @State private var entityTypeChosen = false
    /// Sin tipo elegido de antemano: antes salía «Construcción y oficios» marcado y una consultora lo aceptaba sin verlo
    /// (QA Hudson, H08). El paso 2 no deja seguir hasta elegir uno.
    @State private var kind: Kind?
    @State private var openingBank: Int64 = 0
    @State private var openingCard: Int64 = 0
    @State private var openingDate = Date()
    /// 1.5: «Conectar mi banco al terminar» (canvas `AltaConectar`): el saldo llega del banco.
    @State private var connectBank = false
    /// Ciudad o condado que cobra su parte del sales tax («Austin»); vacío = solo la del estado.
    @State private var localTaxName = ""
    /// Lo que cobra esa ciudad o condado, en % («2»). El usuario (build 9) pidió este orden: el estado con su tasa fija,
    /// la ciudad y su porcentaje, y el total sumado; antes se escribía el total y se deducía la parte local.
    @State private var localRate: Decimal?
    /// Código postal del negocio (sales tax por código postal, `Sales/PostalTax/`): con la tabla, propone la ciudad y su tasa.
    @State private var postalCode = ""
    @State private var errorMessage: String?
    #if os(macOS)
    /// Ancho del formulario, para centrar la columna con márgenes.
    @State private var formWidth: CGFloat = 0
    #endif

    private static let stepCount = 3

    var body: some View {
        Form {
            switch step {
            case 1: companyStep
            case 2: typeStep
            default: bankStep
            }
            if let errorMessage {
                Section { ErrorBanner(message: errorMessage) }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        #if os(macOS)
        // En el Mac el `Form` va a todo el ancho y la columna sale de los márgenes: con el `Form` estrecho, la ventana
        // pintaba arriba la franja blanca de la barra solo a su ancho, cortada sobre el gris (prueba del build 20).
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { formWidth = $0 }
        .contentMargins(.horizontal, max(0, (formWidth - Self.columnWidth) / 2), for: .scrollContent)
        #else
        .frame(maxWidth: Self.columnWidth)
        .frame(maxWidth: .infinity)
        #endif
        .background(Palette.background)
        // Cada paso empieza arriba: el paso 2 heredaba el desplazamiento del 1.
        .id(step)
        // «Listo» sobre el teclado decimal de los saldos (paso 3), que no tiene tecla para cerrarse.
        .keyboardDoneButton()
        .onChange(of: displayName) { suggestEntityType() }
        .onChange(of: legalName) { suggestEntityType() }
        // Otro estado, otra tasa: el total escrito era del anterior.
        .onChange(of: state) { localRate = nil; localTaxName = "" }
        // Con el estado sin elegir, el código postal lo propone (QA Hudson, H13: 07102 no decía New Jersey).
        .onChange(of: postalCode) {
            guard state.isEmpty, let code = PostalState.state(for: postalCode, table: PostalTaxTables.current),
                  StateSalesTax.forState(code) != nil else { return }
            state = code
        }

        #if os(iOS)
        .safeAreaBar(edge: .top, spacing: 0) { if canGoBack { backBar } }
        // Mientras se escribe, la barra se esconde: subía con el teclado y tapaba los campos (en el paso 3, «Fecha del
        // saldo» y la tarjeta).
        .bottomBarHiddenWithKeyboard { bottomBar }
        #else
        .safeAreaInset(edge: .bottom, spacing: 0) { macFooter }
        #endif
        #if DEBUG
        .onAppear(perform: applyQALaunch)
        #endif
    }

    #if DEBUG
    /// Argumentos de QA (solo Debug), para capturas del alta sin tocar la pantalla: `-qa.alta N` abre el paso N con el
    /// nombre «Taller Uno»; `-qa.altaEstado TX` elige el estado; `-qa.altaBanco 1250000` y `-qa.altaTarjeta 30000`
    /// ponen los saldos (en centavos); `-qa.altaCiudad` y `-qa.altaCiudadTasa` la ciudad y su tasa; `-qa.altaCrear 1`
    /// crea la empresa al momento.
    private func applyQALaunch() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "qa.alta") != nil, displayName.isEmpty else { return }
        displayName = "Taller Uno"
        kind = kind ?? .construction
        state = defaults.string(forKey: "qa.altaEstado") ?? state
        // `-qa.altaZip 78702` (con `-qa.tablaZip muestra`): el código postal, para ver la tasa sugerida.
        postalCode = defaults.string(forKey: "qa.altaZip") ?? postalCode
        openingBank = Int64(defaults.integer(forKey: "qa.altaBanco"))
        openingCard = Int64(defaults.integer(forKey: "qa.altaTarjeta"))
        // `-qa.altaConectar 1`: «Conectar mi banco al terminar» encendido.
        connectBank = defaults.bool(forKey: "qa.altaConectar")
        step = min(max(defaults.integer(forKey: "qa.alta"), 1), Self.stepCount)
        // `-qa.altaCiudad Austin -qa.altaCiudadTasa 2`: la ciudad y su tasa (después del cambio de estado, que las borra).
        if let city = defaults.string(forKey: "qa.altaCiudad") {
            let rate = defaults.string(forKey: "qa.altaCiudadTasa").flatMap { Decimal(string: $0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { localTaxName = city; localRate = rate }
        }
        guard defaults.bool(forKey: "qa.altaCrear") else { return }
        createCompany()
        // `-qa.altaGasto 1`: además, un gasto de $45 pagado con el banco (Inicio pasa al tablero con los pasos pendientes).
        guard defaults.bool(forKey: "qa.altaGasto"), let accounts = try? Bookkeeper(context: context).accounts(),
              let bank = accounts.first(where: { $0.subtype == .bank }),
              let supplies = accounts.first(where: { $0.subtype == .operatingExpense }) else { return }
        let expense = Expense(payee: "Office Depot", paymentAccountID: bank.id)
        Bookkeeper(context: context).insert(expense)
        let line = ExpenseLine(details: "Office Depot", amount: 4_500, accountID: supplies.id)
        line.expense = expense
        Bookkeeper(context: context).insert(line)
        try? Bookkeeper(context: context).record(expense)
    }
    #endif

    #if os(macOS)
    private static let columnWidth: CGFloat = 560
    #else
    private static let columnWidth: CGFloat = 600
    #endif

    /// El estado es obligatorio: decide qué sales tax se cobra. Estado + ciudad no puede pasar del 20 %.
    private var canContinue: Bool {
        !displayName.trimmingCharacters(in: .whitespaces).isEmpty && !state.isEmpty && totalRateProblem == nil
    }

    /// «Continuar» del paso en curso: en el 2, además, hace falta el tipo de negocio.
    private var canAdvance: Bool { canContinue && (step != 2 || kind != nil) }

    /// «Para continuar, falta: …» bajo el botón (decisión del usuario: si más testers se perdían con lo obligatorio; dos
    /// de Userbrain se perdieron, 16-nov). La tasa que pasa del 20 % ya tiene su aviso junto al campo.
    private var missingNote: String? {
        var missing: [String] = []
        if displayName.trimmingCharacters(in: .whitespaces).isEmpty { missing.append(String(localized: "el nombre de la empresa")) }
        if state.isEmpty { missing.append(String(localized: "el estado")) }
        if step == 2 && kind == nil { missing.append(String(localized: "el tipo de negocio")) }
        return MissingFields.toContinue(missing)
    }

    /// Tasa estatal base del estado elegido, si la tiene.
    private var stateRateMillionths: Int64? { StateSalesTax.forState(state)?.rateMillionths }

    private var trimmedLocalName: String { localTaxName.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Parte de la ciudad o condado en millonésimas (0 sin ciudad o sin tasa).
    private var localMillionths: Int64 {
        guard !trimmedLocalName.isEmpty, let localRate else { return 0 }
        return max(TaxComponent.millionths(fromPercent: localRate), 0)
    }

    /// Estado + ciudad.
    private var totalMillionths: Int64? { stateRateMillionths.map { $0 + localMillionths } }

    /// Por qué no vale la suma, o `nil` si vale.
    private var totalRateProblem: String? {
        guard let total = totalMillionths, total > 200_000 else { return nil }
        return String(localized: "Revisa la tasa: ningún lugar de EE. UU. cobra más del \(StateTaxNote.percent(200_000)).")
    }

    /// Tipo de empresa según el final del nombre comercial o de la razón social, mientras no se elija a mano.
    private func suggestEntityType() {
        guard !entityTypeChosen else { return }
        entityType = EntityType.suggested(forName: displayName) ?? EntityType.suggested(forName: legalName) ?? .soleProprietorship
    }

    private func advance() {
        if step < Self.stepCount { step += 1 } else { createCompany() }
    }

    /// Paso anterior o, desde el paso 1, la bienvenida.
    private var canGoBack: Bool { step > 1 || onBack != nil }

    private func goBack() {
        if step > 1 { step -= 1 } else { onBack?() }
    }

    // MARK: Encabezado

    /// Encabezado grande centrado del paso (canvas: logotipo o símbolo, título de 34 pt y una frase gris), seguido del
    /// título del primer grupo.
    private func header<Icon: View>(_ title: LocalizedStringKey, subtitle: LocalizedStringKey, group: String,
                                    @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                icon().padding(.bottom, 8)
                Text(title).font(Self.titleFont).foregroundStyle(Palette.ink)
                    // En el iPad el encabezado de la sección lo dejaba en una línea («…tu cu…»).
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle).font(Self.subtitleFont).foregroundStyle(Palette.ink2)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 12)
            .padding(.bottom, 22)
            SectionLabel(text: group).frame(maxWidth: .infinity, alignment: .leading)
        }
        .textCase(nil)
    }

    #if os(macOS)
    private static let titleFont = Font.system(size: 26, weight: .bold)
    private static let subtitleFont = Font.body
    private static let logoSize: CGFloat = 64
    #else
    private static let titleFont = Font.largeTitle.bold()
    private static let subtitleFont = Font.body
    private static let logoSize: CGFloat = 72
    #endif

    // MARK: Paso 1 (`OnbEmpresa`, `AltaPaso1`)

    @ViewBuilder
    private var companyStep: some View {
        Section {
            TextField("Nombre de la empresa", text: $displayName, prompt: Text("Nombre"))
                // En iOS el título del campo no llega a VoiceOver dentro de un formulario: solo leía «Nombre».
                .accessibilityLabel(Text("Nombre de la empresa"))
                #if os(macOS)
                // El grupo ya dice «Nombre de la empresa»: en el Mac el campo lo repetía a su izquierda.
                .labelsHidden()
                #endif
                #if os(iOS)
                .textContentType(.organizationName)
                #endif
        } header: {
            // 1.2: el contador que eligió «Los de mis clientes» en la bienvenida da de alta a su primer cliente.
            header(addsCompany ? "Añade otra empresa" : (forAccountant ? "Tu primer cliente" : "Creemos tu empresa"),
                   subtitle: addsCompany ? "Tendrá sus propios libros: clientes, facturas, impuestos y reportes. La verás en Clientes, junto a las demás."
                                         : (forAccountant ? "Tendrá sus propios libros: clientes, facturas, impuestos y reportes. Después añadirás a los demás desde el panel de clientes."
                                                          : "Estos datos aparecen en tus facturas. Puedes cambiarlos cuando quieras en Ajustes."),
                   group: forAccountant && !addsCompany ? String(localized: "Nombre de la empresa del cliente") : String(localized: "Nombre de la empresa")) {
                LogoMark(size: Self.logoSize)
            }
        }

        // El idioma es de la primera empresa: al añadir otra no hace falta. «¿Ya usas Chirogra en otro aparato?» y los
        // datos de ejemplo pasaron a la bienvenida (`WelcomeView`): el paso 1 queda con los datos de la empresa.
        if !addsCompany {
            AppLanguageSection()
        }

        Section {
            LabeledContent("País o región") { Text("Estados Unidos") }
            LabeledContent("Moneda") { Text("USD · Dólar") }
            Picker("Estado de EE. UU.", selection: $state) {
                // El contador da de alta la empresa de un cliente: no es «tu» estado (QA del 11-nov).
                Text(forAccountant || addsCompany ? "Elige el estado" : "Elige tu estado").tag("")
                ForEach(StateSalesTax.all, id: \.code) { Text(verbatim: $0.name).tag($0.code) }
            }
            PostalCodeField(text: $postalCode)
            postalSuggestion
            // El sales tax en el orden que pidió el usuario (build 9): la tasa del estado, fija; la ciudad o condado y
            // lo que cobra; y el total, sumado, para que se vea de dónde sale cada parte.
            if let stateRate = stateRateMillionths, let info = StateSalesTax.forState(state) {
                LabeledContent {
                    Text(verbatim: StateTaxNote.percent(stateRate))
                } label: {
                    Text("Tasa de \(info.name)")
                }
                optionalField("Ciudad o condado", text: $localTaxName, prompt: "Si cobra su parte")
                if !trimmedLocalName.isEmpty {
                    localRateRow(name: trimmedLocalName)
                    if localMillionths > 0, let total = totalMillionths {
                        LabeledContent {
                            Text(verbatim: StateTaxNote.percent(total)).fontWeight(.semibold).foregroundStyle(Palette.ink)
                        } label: {
                            Text("Tasa total que cobras")
                        }
                    }
                }
            }
            if let problem = totalRateProblem {
                Label { Text(problem) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.negative) }
                    .font(.subheadline)
                    .foregroundStyle(Palette.negative)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let note = StateTaxNote.text(for: state, localMillionths: localMillionths, localName: localTaxName) {
                Label { Text(note) } icon: { Image(systemName: "percent").foregroundStyle(Palette.brand) }
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Picker("Inicio del año fiscal", selection: $fiscalStartMonth) {
                ForEach(1...12, id: \.self) { month in
                    Text(Calendar.current.standaloneMonthSymbols[month - 1].sentenceCased).tag(month)
                }
            }
            // Preelegido por el nombre («… LLC» → LLC); antes el alta no lo preguntaba y toda empresa quedaba como
            // negocio propio.
            Picker("Tipo de empresa", selection: Binding(get: { entityType }, set: { entityType = $0; entityTypeChosen = true })) {
                ForEach(EntityType.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            optionalField("Razón social", text: $legalName)
            optionalField("ID fiscal (EIN)", text: $ein)
        } header: {
            SectionLabel(text: String(localized: "Detalles"))
        } footer: {
            Text("Tus libros se llevan en dólares (USD). El estado decide el sales tax que cobras; es obligatorio.")
        }
    }

    /// Con la tabla de tasas por código postal: «Usar la tasa de Austin (2 %)», que rellena la ciudad y su tasa (el
    /// usuario las ve y las puede cambiar antes de crear la empresa). Si el código es de otro estado, lo dice.
    @ViewBuilder
    private var postalSuggestion: some View {
        if let zip = PostalTaxTable.normalized(postalCode), let zipState = PostalState.state(for: zip, table: PostalTaxTables.current),
           !state.isEmpty, zipState != state {
            // Sin tabla, o con un estado que la tabla no tiene, también avisa (por los tres primeros dígitos).
            Text("El código postal \(zip) es de \(StateSalesTax.forState(zipState)?.name ?? zipState).")
                .font(.footnote).foregroundStyle(Palette.warning)
        } else if PostalTaxTableLoader.status.hasTable, let zip = PostalTaxTable.normalized(postalCode), let rate = PostalTaxTables.current?.rate(for: zip) {
            if !state.isEmpty, rate.state != state {
                Text("El código postal \(zip) es de \(StateSalesTax.forState(rate.state)?.name ?? rate.state).")
                    .font(.footnote).foregroundStyle(Palette.warning)
            } else if rate.localRateMillionths > 0,
                      !(trimmedLocalName == rate.region && localMillionths == rate.localRateMillionths) {
                Button {
                    if state.isEmpty { state = rate.state }
                    // Después del cambio de estado, que borra la ciudad y su tasa.
                    DispatchQueue.main.async {
                        localTaxName = rate.region
                        localRate = Decimal(rate.localRateMillionths) / 10_000
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Usar la tasa de \(rate.region): \(StateTaxNote.percent(rate.localRateMillionths))", systemImage: "sparkles")
                        Text("Total \(StateTaxNote.percent(rate.combinedRateMillionths)) · aproximada: compruébala con tu estado.")
                            .font(.footnote).foregroundStyle(Palette.ink2)
                    }
                    .frame(maxWidth: .infinity, minHeight: Metrics.target, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
        }
    }

    /// «Tasa de Austin»: lo que cobra la ciudad, en % a la derecha.
    private func localRateRow(name: String) -> some View {
        LabeledContent {
            HStack(spacing: 4) {
                TextField("Tasa de \(name)", value: $localRate, format: .number.precision(.fractionLength(0...4)),
                          prompt: Text(verbatim: "0"))
                    .multilineTextAlignment(.trailing)
                    // En el Mac, el campo de un formulario dibuja su título: salía «Tasa de Austin» dos veces.
                    .labelsHidden()
                    .accessibilityLabel(Text("Tasa de \(name)"))
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                Text(verbatim: "%").foregroundStyle(Palette.ink2).accessibilityHidden(true)
            }
        } label: {
            Text("Tasa de \(name)")
        }
        #if os(iOS)
        .labeledContentStyle(.automatic)
        #endif
    }

    /// Campo opcional con su nombre a la izquierda y el texto a la derecha, como las filas del canvas. En iOS el
    /// `TextField` de un formulario no muestra su título, así que va dentro de un `LabeledContent`.
    @ViewBuilder
    private func optionalField(_ title: LocalizedStringKey, text: Binding<String>, prompt: LocalizedStringKey = "Opcional") -> some View {
        #if os(macOS)
        TextField(title, text: text, prompt: Text(prompt))
        #else
        LabeledContent(title) {
            TextField(title, text: text, prompt: Text(prompt))
                .multilineTextAlignment(.trailing)
        }
        // El estilo de la app fija el ancho del valor (`fixedSize`): el campo quedaba del tamaño del texto de ayuda.
        .labeledContentStyle(.automatic)
        #endif
    }

    // MARK: Paso 2 (`OnbTipo`, `AltaPaso2`)

    @ViewBuilder
    private var typeStep: some View {
        Section {
            ForEach(Kind.allCases) { option in kindRow(option) }
        } header: {
            header(forAccountant ? "¿A qué se dedica tu cliente?" : addsCompany ? "¿A qué se dedica la empresa?" : "¿A qué se dedica tu negocio?",
                   subtitle: "Te sugerimos un plan de cuentas listo para usar.",
                   group: String(localized: "Tipo de negocio")) {
                Image(systemName: "building.2")
                    .font(.system(size: Self.logoSize * 0.55, weight: .regular))
                    .foregroundStyle(Palette.brand)
                    .accessibilityHidden(true)
            }
        }

        if let kind {
            let entries = kind.sector.template.entries
            Section {
                Text(suggestedAccounts(entries))
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                HStack(alignment: .firstTextBaseline) {
                    SectionLabel(text: String(localized: "Plan de cuentas sugerido"))
                    Spacer(minLength: 8)
                    SectionLabel(text: String(localized: "\(entries.count) cuentas"))
                }
            } footer: {
                Text("Podrás añadir, renombrar o archivar cuentas en Contabilidad.")
            }
        } else {
            Section {
                Text("Elige el que más se parezca a tu negocio para ver el plan de cuentas que te prepararemos.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Tipo de negocio como fila de lista con su icono de color y la marca de selección en Tinta (en el Mac, también
    /// cuántas cuentas trae su plan, como `AltaPaso2`).
    private func kindRow(_ option: Kind) -> some View {
        let selected = kind == option
        return Button { kind = option } label: {
            HStack(spacing: 12) {
                IconTile(systemImage: option.systemImage, foreground: option.color)
                Text(option.title).foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                #if os(macOS)
                Text("\(option.sector.template.entries.count) cuentas").font(.subheadline).foregroundStyle(Palette.ink2)
                #endif
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.brand)
                    .opacity(selected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: Metrics.target)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Cuentas propias del sector (ingresos, costos, inventario) en una frase, y cuántas más se crearán. En el mismo
    /// idioma con que `setUpCompany` creará las cuentas.
    private func suggestedAccounts(_ entries: [ChartTemplate.Entry]) -> String {
        let featured = entries.filter { [.sales, .costOfGoodsSold, .inventory, .operatingExpense].contains($0.subtype) }
            .prefix(6).map { $0.name(for: .current) }
        let names = featured.joined(separator: ", ")
        let rest = entries.count - featured.count
        return rest > 0 ? String(localized: "\(names) y \(rest) más.") : names
    }

    // MARK: Paso 3: saldo del banco

    @ViewBuilder
    private var bankStep: some View {
        OpeningBalanceFields(bank: $openingBank, card: $openingCard, date: $openingDate, fromBank: connectBank,
                             showsCard: !offersBankConnection) {
            // «Con cuánto empiezas», no «cuánto tiene hoy»: quien empieza los libros en una fecha pasada pone el saldo de
            // ese día (QA Hudson, H01).
            header(forAccountant ? "¿Con cuánto dinero empiezan los libros de tu cliente?"
                   : addsCompany ? "¿Con cuánto dinero empiezan los libros de la empresa?" : "¿Con cuánto dinero empiezas tus libros?",
                   subtitle: forAccountant || addsCompany
                   ? "Así «Efectivo disponible» empieza con el dinero que de verdad tiene. Si ahora no lo sabes, salta este paso: podrás ponerlo desde Inicio."
                   : "Así «Efectivo disponible» empieza con el dinero que de verdad tienes. Si ahora no lo sabes, salta este paso: podrás ponerlo desde Inicio.",
                   group: String(localized: "Cuenta del banco")) {
                Image(systemName: "building.columns")
                    .font(.system(size: Self.logoSize * 0.55, weight: .regular))
                    .foregroundStyle(Palette.brand)
                    .accessibilityHidden(true)
            }
        }
        if offersBankConnection {
            Section {
                // El interruptor a la derecha del texto (canvas `Alta`): con el texto de etiqueta del `Toggle`, iOS 27 lo
                // bajaba debajo de las dos líneas.
                HStack(spacing: 12) {
                    IconTile(systemImage: "link")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Conectar mi banco al terminar").foregroundStyle(Palette.ink)
                        Text("El saldo y los movimientos llegan solos · con Chirogra + Bank")
                            .font(.footnote).foregroundStyle(Palette.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
                    Toggle("Conectar mi banco al terminar", isOn: $connectBank.animation())
                        .labelsHidden()
                        .tint(Palette.green)
                        .accessibilityHint(Text("El saldo y los movimientos llegan solos · con Chirogra + Bank"))
                }
                .padding(.vertical, 4)
            } footer: {
                Text("Es opcional. También puedes importar un CSV u OFX más tarde, con cualquier plan.")
            }
            // La tarjeta, después del interruptor (canvas `Alta`); con el banco conectado su saldo también llega.
            if !connectBank { OpeningCardSection(card: $openingCard) }
        }
    }

    /// Conectar el banco al terminar: en el alta de una empresa propia (no en la de un cliente del contador, cuyo banco
    /// conecta el cliente con su cuenta de Chirogra).
    private var offersBankConnection: Bool { !forAccountant }

    private var hasOpeningBalances: Bool { !connectBank && (openingBank > 0 || openingCard > 0) }

    /// «Saltar por ahora»: crea la empresa sin saldos.
    private func skipBalances() {
        openingBank = 0
        openingCard = 0
        connectBank = false
        createCompany()
    }

    // MARK: Barra de abajo

    /// «2 de 3», como los recorridos y la bienvenida (antes, puntos redondos; repaso visual, build 56).
    private var stepDots: some View {
        PasoIndicador(actual: step, total: Self.stepCount)
    }

    private var primaryTitle: LocalizedStringKey {
        switch step {
        case 1: "Continuar"
        #if os(macOS)
        case 2: "Continuar"
        #else
        case 2: "Usar este plan"
        #endif
        default: connectBank ? "Crear y conectar mi banco" : "Crear empresa"
        }
    }

    #if os(iOS)
    /// Barra de vidrio que flota abajo (canvas `OnbEmpresa`): puntos de paso, «Continuar» y, en el paso 1, los datos de
    /// ejemplo para probar la app.
    private var bottomBar: some View {
        VStack(spacing: 12) {
            stepDots
            Button(primaryTitle, action: advance)
                .buttonStyle(.primary)
                .disabled(!canAdvance)
            if let missingNote {
                Text(missingNote).font(.footnote).foregroundStyle(Palette.ink2)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            if step == Self.stepCount {
                Button("Saltar por ahora", action: skipBalances)
                    .font(.body.weight(.semibold))
                    .frame(minHeight: Metrics.target)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, step == Self.stepCount ? 2 : 12)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
        .frame(maxWidth: Self.columnWidth)
    }

    /// «Atrás» del paso 2: círculo de vidrio arriba a la izquierda (canvas `OnbTipo`).
    private var backBar: some View {
        HStack {
            Button(action: goBack) {
                Image(systemName: "chevron.left").font(.title3.weight(.semibold))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .tint(Palette.ink)
            .accessibilityLabel("Atrás")
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .frame(maxWidth: Self.columnWidth)
    }
    #else
    /// Pie de la ventana del Mac (`AltaPaso1`, `AltaPaso2`): puntos de paso a la izquierda; «Atrás» y la acción a la
    /// derecha, con Retorno.
    private var macFooter: some View {
        HStack(spacing: 12) {
            stepDots
            Spacer(minLength: 12)
            if let missingNote {
                Text(missingNote).font(.callout).foregroundStyle(Palette.ink2).lineLimit(2)
            }
            if step == Self.stepCount {
                Button("Saltar por ahora", action: skipBalances).buttonStyle(.link)
            }
            // Al añadir otra empresa, el paso 1 cierra la hoja: «Cancelar» aquí y no en otra barra debajo (QA del 10-nov).
            Button(step == 1 && addsCompany ? "Cancelar" : "Atrás", action: goBack)
                .disabled(!canGoBack)
            Button(primaryTitle, action: advance)
                .buttonStyle(.primaryCompact)
                .keyboardShortcut(.defaultAction)
                .disabled(!canAdvance)
        }
        .controlSize(.regular)
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 22)
        .background(Palette.background)
    }
    #endif

    // MARK: Acciones

    private func createCompany() {
        do {
            let name = displayName.trimmingCharacters(in: .whitespaces)
            // Otra empresa: con un id nuevo y dentro del límite del plan. `setUpCompany` la deja activa, así que lo que
            // sigue (`Bookkeeper(context:)`) ya va a la nueva.
            let base = Bookkeeper(context: context)
            let company = try (addsCompany ? base.forNewCompany() : base).setUpCompany(
                legalName: legalName.isEmpty ? name : legalName, displayName: name, entityType: entityType,
                state: state, sector: (kind ?? .professional).sector
            )
            company.fiscalYearStartMonth = fiscalStartMonth
            company.ein = ein.trimmingCharacters(in: .whitespaces)
            company.postalCode = postalCode.trimmingCharacters(in: .whitespaces)
            try context.save()
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        // La empresa ya existe: el alta se cierra (la raíz pasa a la app) y lo que falle después no se vería aquí. Se
        // avisa en la app (`SetupIssue`) y se sigue: la tasa y el saldo de apertura se pueden poner luego.
        let books = Bookkeeper(context: context)
        var problems: [String] = []
        do {
            // La tasa estatal base como impuesto predeterminado (nada en los estados sin sales tax estatal).
            try books.setUpSalesTax(totalMillionths: localMillionths > 0 ? totalMillionths : nil, localName: trimmedLocalName)
        } catch {
            problems.append(String(localized: "No se pudo crear la tasa de sales tax: \(error.localizedDescription) Añádela en Impuestos."))
        }
        if hasOpeningBalances {
            do {
                try books.recordOpeningBalances(bank: openingBank, creditCard: openingCard,
                                                on: Calendar.current.startOfDay(for: openingDate))
            } catch {
                problems.append(String(localized: "No se pudo registrar el saldo de apertura: \(error.localizedDescription) Regístralo en Contabilidad con un asiento."))
            }
        }
        if !problems.isEmpty { SetupIssue.shared.message = problems.joined(separator: "\n\n") }
        if connectBank, let companyID = (try? books.company())?.id {
            // 1.5: al verse la app, «Conectar banco»; el tutorial de seguir, al cerrarla.
            BankSetupConnect.shared.request(company: companyID, tutorialAfter: !addsCompany)
        } else if !addsCompany {
            // 1.4: su propia empresa (no otra del contador): al llegar a Inicio, el tutorial de seguir.
            Recorrido.pedirGuiado()
        }
        onFinish?()
    }

}

/// Lo que falló al terminar el alta, después de crear la empresa (la tasa o el saldo de apertura). Lo enseña la raíz:
/// el alta ya no está a la vista.
@MainActor
@Observable
final class SetupIssue {
    static let shared = SetupIssue()
    var message: String?
}

#Preview {
    OnboardingView().modelContainer(try! ChirograStore.makeContainer(inMemory: true))
}
