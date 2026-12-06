import ChirograData
import SwiftData
import SwiftUI

/// Ajustes (canvas `AjustesEmpresa`, `AjustesPlantilla`, `AjustesFormatos`, `AjustesDatos`, `MacAjustes`): formularios
/// agrupados del sistema. «Usuarios y permisos» es de fase 2: no sale.
struct SettingsView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if os(iOS)
    @LayoutSizeClass private var sizeClass
    #endif

    /// `MacAjustes` en iPad y Mac (hasta AX3); la lista del iPhone en pantallas estrechas.
    private var isWide: Bool {
        #if os(iOS)
        if sizeClass != .regular { return false }
        #endif
        return dynamicTypeSize < .accessibility4
    }

    var body: some View {
        if isWide {
            SettingsWideView()
        } else {
            List { SettingsLinks() }
                .listRowBackground(Palette.surface)
                .screenBackground()
                .navigationTitle("Ajustes")
                .headerTitle()
        }
    }
}

/// Páginas de Ajustes, con su icono de color como en Ajustes del sistema (canvas `MacAjustes`).
enum SettingsPage: String, CaseIterable, Identifiable {
    // `payments` (Cobro en línea, `Sales/PayNow/PaymentSettingsView.swift`): agente de recibos y cobro, 1.1.
    // `security` (Face ID o Touch ID) se separó de `data` en el build 40: antes las dos filas de «Más» abrían la misma
    // pantalla (pedido del usuario del 12-nov: «separarlas de verdad»).
    // `notices` (1.4): el resumen diario de avisos y los avisos de las citas (`NoticeDigestSettings`).
    // `account` (1.5): Cuenta de Chirogra, solo con sesión (para el banco conectado).
    case profile, template, payments, formats, notices, companies, data, security, account
    var id: String { rawValue }

    var title: String {
        switch self {
        case .profile: String(localized: "Perfil de la empresa")
        case .template: String(localized: "Plantilla de factura")
        case .payments: String(localized: "Cobro en línea")
        case .formats: String(localized: "Moneda y formatos")
        case .notices: String(localized: "Avisos")
        case .companies: String(localized: "Empresas")
        case .data: String(localized: "iCloud y copias")
        case .security: String(localized: "Seguridad")
        case .account: String(localized: "Cuenta de Chirogra")
        }
    }

    var symbol: String {
        switch self {
        case .profile: "building.2.fill"
        case .template: "doc.richtext.fill"
        case .payments: "creditcard.fill"
        case .formats: "dollarsign"
        case .notices: "bell.badge.fill"
        case .companies: "building.2.fill"
        case .data: "icloud.fill"
        case .security: "faceid"
        case .account: "person.crop.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .profile: Palette.blue
        case .template: Palette.indigo
        case .payments: Palette.pink
        case .formats: Palette.green
        case .notices: Palette.red
        case .companies: Palette.orange
        case .data: Palette.teal
        case .security: Palette.red
        case .account: Palette.brandFill
        }
    }
}

/// Ajustes en iPad y Mac (canvas `MacAjustes`): las páginas a la izquierda, con la elegida rellena de Tinta y texto
/// blanco, y su formulario a la derecha, de 640 pt como máximo.
struct SettingsWideView: View {
    @Environment(\.modelContext) private var context
    /// Solo en el iPad a pantalla completa (en el Mac no hay recorrido): «Ver el recorrido otra vez».
    @Environment(Recorrido.self) private var recorrido: Recorrido?
    @ActiveCompanyQuery private var companies: [Company]
    #if DEBUG
    /// `-qa.ajustes data` (solo Debug): la página con la que arranca.
    @State private var page: SettingsPage = UserDefaults.standard.string(forKey: "qa.ajustes").flatMap(SettingsPage.init(rawValue:)) ?? .profile
    #else
    @State private var page: SettingsPage = .profile
    #endif
    @State private var saved = false

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(SettingsPage.allCases.filter { $0 != .account || ChirograAccount.shared.isSignedIn }) { option in pageRow(option) }
                    Divider().padding(.vertical, 6)
                    guideRow
                    if let recorrido, recorrido.esIPad {
                        tourRow(recorrido)
                        learnByDoingRow(recorrido)
                    }
                    #if os(macOS)
                    if let recorrido { learnByDoingRow(recorrido) }
                    #endif
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .frame(width: Self.navWidth)
            .scrollIndicators(.never)
            // La columna maestra (pedido el 8-nov): en el Mac, blanca sobre el suelo gris de los formularios. En el
            // iPad, la tarjeta gris de las demás listas e Inicio (`MasterCardPage`; pedido del usuario, 21-nov: «el
            // maestro detalle debe parecerse a los otros»).
            #if os(iOS)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Palette.masterColumn)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .padding(.leading, 8)
            .padding(.bottom, 8)
            #else
            .background(Palette.masterColumn)
            #endif
            #if os(macOS)
            Divider()
            #endif
            Group {
                if let company = companies.first {
                    switch page {
                    case .profile: CompanyProfileView(company: company, embedded: true)
                    case .template: InvoiceTemplateView(company: company, embedded: true)
                    case .payments: PaymentSettingsView(company: company, embedded: true)
                    case .formats: FormatsView(company: company, embedded: true)
                    case .notices: NoticeDigestSettings(embedded: true)
                    case .companies: CompaniesView(embedded: true)
                    case .data: ICloudAndBackupsView(embedded: true)
                    case .security: SecurityView(embedded: true)
                    case .account: ChirograAccountView()
                    }
                }
            }
            #if os(macOS)
            // En el Mac el límite de 640 pt lo pone `SettingsForm` dentro de su `ScrollView`.
            .frame(maxWidth: .infinity)
            #else
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            #endif
        }
        .background(Palette.background)
        #if os(macOS)
        .navigationTitle(page.title)
        .navigationSubtitle(String(localized: "Ajustes"))
        #else
        .navigationTitle("Ajustes")
        #endif
        .headerTitle()
        .toolbar {
            if page == .profile || page == .template {
                ToolbarItem(placement: .primaryAction) {
                    Button(saved ? String(localized: "Guardado ✓") : String(localized: "Guardar cambios")) {
                        try? context.save()
                        saved = true
                    }
                    .tint(saved ? Palette.positive : Palette.ink)
                }
            }
        }
        .onDisappear { try? context.save() }
        .onChange(of: page) { _, _ in try? context.save() }
        #if DEBUG
        // `-qa.ajustes plantilla`: abre la página de la plantilla de factura.
        .task { if UserDefaults.standard.string(forKey: "qa.ajustes") == "plantilla" { page = .template } }
        #endif
    }

    private func pageRow(_ option: SettingsPage) -> some View {
        let selected = page == option
        return Button { page = option; saved = false } label: {
            HStack(spacing: 8) {
                IconTile(systemImage: option.symbol, foreground: option.color)
                Text(option.title)
                    .foregroundStyle(selected ? Palette.onBrandFill : Palette.ink)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(minHeight: Self.rowHeight)
            .background(selected ? Palette.brandFill : .clear, in: RoundedRectangle(cornerRadius: Self.rowRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// iPad: vuelve a Inicio con su recorrido; las demás secciones lo enseñan otra vez al abrirlas (en el iPhone está en
    /// «Más › Ayuda»).
    private func tourRow(_ recorrido: Recorrido) -> some View {
        Button { recorrido.repetirTodo() } label: {
            HStack(spacing: 8) {
                IconTile(systemImage: "hand.point.up.left", foreground: Palette.brand)
                Text("Ver el recorrido otra vez")
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(minHeight: Self.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 1.4: el tutorial de seguir otra vez (cliente, factura, gasto e impuestos haciéndolos de verdad), desde Inicio.
    private func learnByDoingRow(_ recorrido: Recorrido) -> some View {
        Button { recorrido.repetirGuiado() } label: {
            HStack(spacing: 8) {
                IconTile(systemImage: "hand.tap", foreground: Palette.brand)
                Text("Aprende haciendo")
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(minHeight: Self.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// «Guía de uso» bajo las páginas: abre chirogra.com en el navegador (no es una página de Ajustes).
    private var guideRow: some View {
        Link(destination: ChirograLinks.guide) {
            HStack(spacing: 8) {
                IconTile(systemImage: "questionmark.circle", foreground: Palette.blue)
                Text("Guía de uso")
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.ink2)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .frame(minHeight: Self.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("Se abre en el navegador"))
    }

    #if os(macOS)
    private static let navWidth: CGFloat = 220
    private static let rowHeight: CGFloat = 30
    private static let rowRadius: CGFloat = 7
    #else
    /// El ancho de la tarjeta de las listas maestro (`MasterCardPage`).
    private static let navWidth: CGFloat = 340
    private static let rowHeight: CGFloat = 44
    private static let rowRadius: CGFloat = 12
    #endif
}

/// Lista de Ajustes de pantallas estrechas: filas con el icono de color de cada página.
struct SettingsLinks: View {
    /// En «Más» del iPhone el perfil ya se abre desde la fila de la empresa.
    var showsCompanyProfile = true
    @ActiveCompanyQuery private var companies: [Company]

    var body: some View {
        if let company = companies.first {
            if showsCompanyProfile {
                link(.profile) { CompanyProfileView(company: company) }
            }
            link(.template) { InvoiceTemplateView(company: company) }
            link(.payments) { PaymentSettingsView(company: company) }
            link(.formats) { FormatsView(company: company) }
            link(.notices) { NoticeDigestSettings() }
            link(.companies) { CompaniesView() }
        }
        link(.data) { ICloudAndBackupsView() }
        link(.security) { SecurityView() }
        GuideLinkRow()
    }

    private func link<Destination: View>(_ page: SettingsPage, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 12) {
                IconTile(systemImage: page.symbol, foreground: page.color)
                Text(page.title).foregroundStyle(Palette.ink)
            }
        }
    }
}

/// Campo de texto de un formulario de Ajustes con su nombre a la izquierda (canvas: «Nombre comercial · Ríos…»).
/// En iOS el `TextField` de un formulario no muestra su título, así que va en un `LabeledContent` con el estilo del
/// sistema (el de la app fija el ancho del valor y el campo quedaba del tamaño del texto de ayuda).
private struct SettingsField: View {
    enum Kind { case text, email, phone }

    let title: LocalizedStringKey
    @Binding var text: String
    var prompt: LocalizedStringKey = "Opcional"
    var kind: Kind = .text

    var body: some View {
        #if os(macOS)
        // Fuera del `Form` del sistema (`SettingsForm`): el nombre a la izquierda y el campo, sin marco, a la derecha.
        LabeledContent(title) {
            TextField(title, text: $text, prompt: Text(prompt))
                .textFieldStyle(.plain)
                .labelsHidden()
                .foregroundStyle(Palette.ink)
        }
        #else
        LabeledContent(title) {
            TextField(title, text: $text, prompt: Text(prompt))
                .multilineTextAlignment(.trailing)
                .keyboardType(kind == .email ? .emailAddress : kind == .phone ? .phonePad : .default)
                .textContentType(kind == .email ? .emailAddress : kind == .phone ? .telephoneNumber : nil)
                .textInputAutocapitalization(kind == .email ? .never : .words)
                .autocorrectionDisabled(kind != .text)
        }
        .labeledContentStyle(.automatic)
        #endif
    }
}

/// Perfil de la empresa (canvas `AjustesEmpresa`, `MacAjustes` · Perfil): identidad, contacto, dirección y año fiscal.
/// Se guarda al salir (y con «Guardar cambios» en iPad y Mac). El logotipo queda para después.
struct CompanyProfileView: View {
    @Bindable var company: Company
    /// Dentro de `SettingsWideView`: el título de la ventana sigue siendo «Ajustes».
    var embedded = false
    @Environment(\.modelContext) private var context
    /// Qué pasó con el sales tax al cambiar el estado (se creó la tasa, o no se pudo).
    @State private var stateTaxNote: String?

    var body: some View {
        SettingsForm {
            SettingsSection {
                SettingsField(title: "Nombre comercial", text: $company.displayName, prompt: "Obligatorio")
                SettingsField(title: "Razón social", text: $company.legalName, prompt: "Obligatorio")
                SettingsPicker("Tipo de empresa", selection: $company.entityTypeRaw) {
                    ForEach(EntityType.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                SettingsField(title: "ID fiscal (EIN)", text: $company.ein)
            } header: {
                SectionLabel(text: String(localized: "Identidad"))
            }
            SettingsSection {
                SettingsField(title: "Correo", text: $company.email, prompt: "Correo de facturación", kind: .email)
                SettingsField(title: "Teléfono", text: $company.phone, kind: .phone)
            } header: {
                SectionLabel(text: String(localized: "Contacto"))
            }
            SettingsSection {
                SettingsTextArea(title: "Dirección", text: $company.address, prompt: Text("Calle, ciudad y código postal"), lines: 1...4)
                SettingsPicker("Estado de EE. UU.", selection: $company.state) {
                    Text("—").tag("")
                    ForEach(USState.all, id: \.self) { Text($0).tag($0) }
                }
                // Sales tax por código postal (`Sales/PostalTax/`): la tasa aproximada del ZIP del negocio.
                PostalCodeField(text: $company.postalCode)
                PostalTaxSuggestionView(postalCode: company.postalCode)
            } header: {
                SectionLabel(text: String(localized: "Dirección"))
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Estos datos aparecen en el encabezado de tus facturas.")
                    if let stateTaxNote { Text(stateTaxNote).foregroundStyle(Palette.ink) }
                }
            }
            SettingsSection {
                SettingsPicker("Inicio del año fiscal", selection: $company.fiscalYearStartMonth) {
                    ForEach(1...12, id: \.self) { month in
                        Text(Calendar.current.standaloneMonthSymbols[month - 1].sentenceCased).tag(month)
                    }
                }
            }
        }
        .screenBackground()
        .modifier(TitleUnlessEmbedded(title: "Perfil de la empresa", embedded: embedded))
        .onDisappear { try? context.save() }
        // Otro estado: su tasa estatal en Impuestos (y como predeterminada si la de antes era la estatal sola).
        .onChange(of: company.state) { old, new in stateChanged(from: old, to: new) }
        #if DEBUG
        // `-qa.zipEmpresa 78702` (con `-qa.tablaZip muestra`): el código postal del negocio, para la tasa sugerida.
        .onAppear { if let zip = UserDefaults.standard.string(forKey: "qa.zipEmpresa") { company.postalCode = zip } }
        #endif
    }

    private func stateChanged(from old: String, to new: String) {
        do {
            let books = Bookkeeper(context: context).forCompany(company.id)
            if let rate = try books.stateChanged(from: old, to: new) {
                stateTaxNote = String(localized: "Sales tax de \(rate.name): \(rate.percent)% en Impuestos. Revisa allí si también cobras una tasa local.")
            } else {
                stateTaxNote = nil
            }
        } catch {
            stateTaxNote = String(localized: "No se pudo crear la tasa del estado: \(error.localizedDescription)")
        }
    }
}

/// Moneda y formatos (canvas `AjustesFormatos`): una vista previa con la última factura y cómo se escriben importes,
/// fechas e idioma. Siguen la región y el idioma del dispositivo (decisión del usuario), así que se muestran, no se eligen.
struct FormatsView: View {
    let company: Company
    /// Dentro de `SettingsWideView`: el título de la ventana sigue siendo «Ajustes».
    var embedded = false
    @CompanyQuery private var invoices: [Invoice]

    var body: some View {
        SettingsForm {
            SettingsSection {
                // La última factura emitida, con su importe y vencimiento reales; sin facturas, un ejemplo genérico.
                let sample = invoices.filter { !$0.number.isEmpty }.max { $0.issueDate < $1.issueDate }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vista previa · Factura \(sample?.number ?? "F-0000")")
                        .font(.footnote).foregroundStyle(Palette.ink2)
                    Text((sample?.total ?? 255_805).money).font(.amount(34)).foregroundStyle(Palette.ink)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text("Vence el \((sample?.dueDate ?? Date.now.addingTimeInterval(15 * 86_400)).shortDate)")
                        .font(.subheadline).foregroundStyle(Palette.ink2)
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            SettingsSection {
                // El nombre de la moneda lo da el sistema en el idioma y la región del teléfono.
                LabeledContent("Moneda base", value: Locale.current.localizedString(forCurrencyCode: company.currencyCode)
                    .map { "\(company.currencyCode) · \($0.sentenceCased)" } ?? company.currencyCode)
                LabeledContent("Separadores", value: Decimal(string: "1234.56")?.formatted(.number.precision(.fractionLength(2))) ?? "1,234.56")
            } header: {
                SectionLabel(text: String(localized: "Moneda"))
            }
            SettingsSection {
                // La fecha como la escribe la app («20 nov 2026»), no en cifras: la app no muestra fechas en cifras
                // (repaso visual, build 56).
                LabeledContent("Formato de fecha", value: Date.now.shortDate)
                AppLanguageRow(title: "Idioma", showsIcon: false)
                LabeledContent("Inicio del año fiscal", value: Calendar.current.standaloneMonthSymbols[max(0, min(11, company.fiscalYearStartMonth - 1))].sentenceCased)
                LabeledContent("Primer día de la semana", value: Calendar.current.standaloneWeekdaySymbols[Calendar.current.firstWeekday - 1].sentenceCased)
            } header: {
                SectionLabel(text: String(localized: "Fechas e idioma"))
            } footer: {
                #if os(iOS)
                Text("Los separadores y el formato de fecha siguen la región de tu dispositivo (Ajustes › General › Idioma y región). El idioma de Chirogra se cambia en Ajustes › Apps › Chirogra › Idioma: toca «Idioma» para ir allí.")
                #else
                Text("Los separadores y el formato de fecha siguen la región de tu Mac. Para el idioma de Chirogra, pulsa «Cambiar…»: en Ajustes del Sistema › General › Idioma y región, en «Aplicaciones» pulsa «+», elige Chirogra y el idioma, y vuelve a abrir Chirogra.")
                #endif
            }
        }
        .screenBackground()
        .modifier(TitleUnlessEmbedded(title: "Moneda y formatos", embedded: embedded))
    }
}

/// iCloud y copias (canvas `AjustesDatos`): sincronización, suscripción y copias de seguridad (`BackupSection`), como
/// filas con icono de color. Con los datos de ejemplo, arriba, «Empezar con mi empresa» (`SampleBooksSection`); con
/// libros propios, abajo, «Borrar todo y empezar de cero» (`StartOverSection`). El
/// bloqueo con Face ID o Touch ID tiene su propia página, `SecurityView` (build 40).
struct ICloudAndBackupsView: View {
    /// Dentro de `SettingsWideView`: el título de la ventana sigue siendo «Ajustes».
    var embedded = false
    @AppStorage(ChirograStore.syncEnabledKey) private var iCloudSyncEnabled = true

    var body: some View {
        SettingsForm {
            // Solo con los datos de ejemplo: «Empezar con mi empresa», también para quien ocultó el aviso de Inicio.
            SampleBooksSection()
            SettingsSection {
                HStack(spacing: 12) {
                    IconTile(systemImage: "icloud.fill", foreground: Palette.blue)
                    Toggle(isOn: $iCloudSyncEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Sincronizar con iCloud")
                            // `AjustesDatos`: estado con un punto de color.
                            HStack(spacing: 6) {
                                StatusDot(color: iCloudSyncEnabled ? Palette.green : Palette.gray)
                                Text(iCloudSyncEnabled ? String(localized: "Activado · iPhone, iPad y Mac") : String(localized: "Solo en este dispositivo"))
                            }
                            .font(Self.detailFont)
                            .foregroundStyle(iCloudSyncEnabled ? Palette.positive : Palette.ink2)
                        }
                    }
                }
            } header: {
                SectionLabel(text: "iCloud")
            } footer: {
                Text("Tus libros viajan cifrados en tu cuenta privada de iCloud entre tu iPhone, iPad y Mac. El cambio se aplica al volver a abrir la app.")
            }
            SubscriptionSection()
            BackupSection()
            // «Borrar todo y empezar de cero» (build 42), abajo del todo. Con los de ejemplo, «Empezar con mi empresa» arriba.
            StartOverSection()
        }
        // Interruptores como los del canvas (en el Mac, el de casilla salía por defecto en los formularios).
        .toggleStyle(.switch)
        .screenBackground()
        .modifier(TitleUnlessEmbedded(title: "iCloud y copias", embedded: embedded))
    }

    #if os(macOS)
    private static let detailFont = Font.subheadline
    #else
    private static let detailFont = Font.footnote
    #endif
}

/// Seguridad (build 40): el bloqueo con Face ID o Touch ID y dónde se protege un mes cerrado. Antes era la última
/// sección de «Datos y seguridad», y «Seguridad» de «Más» abría esa misma pantalla bajada hasta aquí.
struct SecurityView: View {
    /// Dentro de `SettingsWideView`: el título de la ventana sigue siendo «Ajustes».
    var embedded = false
    @AppStorage("appLockEnabled") private var appLockEnabled = false
    @State private var lockUnavailable = false
    @ActiveCompanyQuery private var companies: [Company]

    var body: some View {
        SettingsForm {
            // Eric (Beta Family, build 55) pedía saber qué protege la app: la explicación, arriba (`BooksProtectionView`).
            SettingsSection { BooksProtectionLink() }
            SettingsSection {
                HStack(spacing: 12) {
                    IconTile(systemImage: "faceid", foreground: Palette.green)
                    Toggle("Bloquear con Face ID o Touch ID", isOn: Binding(
                        get: { appLockEnabled },
                        set: { enabled in
                            lockUnavailable = enabled && !AppLock.isAvailable
                            appLockEnabled = enabled && !lockUnavailable
                        }
                    ))
                }
            } header: {
                SectionLabel(text: String(localized: "Bloqueo de la app"))
            } footer: {
                if lockUnavailable {
                    Text("Para bloquear Chirogra, primero configura un código, Face ID o Touch ID en los ajustes del dispositivo.")
                        .foregroundStyle(Palette.negative)
                } else {
                    Text("Chirogra se bloquea cada vez que pasa a segundo plano.")
                }
            }
            SettingsSection {
                HStack(spacing: 12) {
                    IconTile(systemImage: "lock.fill", foreground: Palette.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Contraseña de cierre").foregroundStyle(Palette.ink)
                        Text(companies.first?.hasClosingPassword == true ? String(localized: "Fijada") : String(localized: "Sin fijar"))
                            .font(.footnote)
                            .foregroundStyle(Palette.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            } header: {
                SectionLabel(text: String(localized: "Meses cerrados"))
            } footer: {
                Text("Protege los meses que ya cerraste: sin ella, cualquiera que abra la app puede registrar en ellos escribiendo un motivo. Se fija en Contabilidad › Cierre de periodo.")
            }
        }
        .toggleStyle(.switch)
        .screenBackground()
        .modifier(TitleUnlessEmbedded(title: "Seguridad", embedded: embedded))
    }
}

extension EntityType {
    var title: String {
        switch self {
        case .soleProprietorship: String(localized: "Negocio propio (sole proprietorship)")
        case .llc: String(localized: "LLC")
        case .sCorp: String(localized: "S corporation")
        case .cCorp: String(localized: "C corporation")
        case .partnership: String(localized: "Sociedad (partnership)")
        }
    }
}

enum USState {
    static let all = [
        "AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "DC", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS", "KY", "LA", "ME",
        "MD", "MA", "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK", "OR", "PA", "PR",
        "RI", "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY",
    ]
}

/// Título de una página de Ajustes abierta encima (pequeño y centrado, como en el canvas); dentro de
/// `SettingsWideView`, ninguno: manda el de la ventana.
private struct TitleUnlessEmbedded: ViewModifier {
    let title: LocalizedStringKey
    let embedded: Bool
    func body(content: Content) -> some View {
        if embedded { content } else { content.navigationTitle(title).inlineTitle() }
    }
}
