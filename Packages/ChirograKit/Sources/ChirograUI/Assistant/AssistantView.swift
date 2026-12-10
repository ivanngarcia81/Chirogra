import ChirograCore
import ChirograData
import SwiftData
import SwiftUI

/// El símbolo del asistente: los tres bloques del icono «Ecuación» (`LogoGlyph`) sin el cuadro azul marino de fondo
/// (decisión del usuario del 30-nov; antes, del 26 al 30-nov, los lápices y la ρ del icono «chirogra pencils», y antes la
/// chispa). Los activos en azafrán como en el icono; los pasivos en el color de la marca y el capital en la marca más
/// clara, porque el bloque blanco del icono no se vería sobre el vidrio claro de la burbuja.
struct AssistantMark: View {
    var size: CGFloat = 24

    /// Lo que ocupan los bloques en el lienzo de 1024 de `LogoGlyph` (de x 224 a 800, de y 232 a 792; centrados en 512).
    private static let glyphWidth: CGFloat = 576

    var body: some View {
        let canvas = size * 1024 / Self.glyphWidth
        ZStack {
            ForEach(LogoGlyph.Part.allCases, id: \.self) { part in
                LogoGlyph(part: part).fill(color(part))
            }
        }
        .frame(width: canvas, height: canvas)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func color(_ part: LogoGlyph.Part) -> Color {
        switch part {
        case .assets: Palette.logoAssets
        case .liabilities: Palette.brand
        case .equity: Palette.brand.opacity(0.5)
        }
    }
}

/// La burbuja flotante (canvas `EntradaB`, `iPadEntradaB`; decisión del usuario del 25-nov): botón redondo de vidrio con
/// el símbolo del asistente, abajo a la derecha, en todas las pantallas. En el Mac también desde el 26-nov (antes era
/// un botón de la barra), un poco más chica y a la izquierda del inspector de la pantalla (`assistantBubbleArea`).
struct AssistantBubble: View {
    @State private var assistant = AssistantState.shared

    #if os(macOS)
    private let diameter: CGFloat = 48
    #else
    private let diameter: CGFloat = 56
    #endif

    var body: some View {
        if !assistant.isOpen && !assistant.bubbleScrolledAway {
            Button { assistant.isOpen = true } label: {
                AssistantMark(size: diameter * 0.54)
                    .frame(width: diameter, height: diameter)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            .help(Text("Asistente (⌘K)"))
            .accessibilityLabel("Asistente")
            .accessibilityHint(Text("Pregunta por tus números o registra con una frase"))
            .transition(.scale.combined(with: .opacity))
        }
    }
}

/// El asistente: hoja en el iPhone y panel al lado en el iPad y el Mac (canvas `Asistente`, `iPadAsistente`).
struct AssistantView: View {
    @Environment(\.modelContext) private var context
    @State private var assistant = AssistantState.shared
    @State private var connectivity = AssistantConnectivity.shared
    @State private var subscription = SubscriptionStore.shared
    @ReportBasisSetting private var basis
    @State private var draft = ""
    @FocusState private var composing: Bool

    /// En el panel de la derecha (iPad y Mac): cabecera propia con el título y la «X» dentro del panel. Con la pila de
    /// navegación de la hoja, en el iPad la «X» y el título se iban a la barra del detalle, lejos del panel (26-nov).
    var panel = false

    var body: some View {
        Group {
            if panel {
                VStack(spacing: 0) {
                    panelHeader
                    Divider()
                    content
                }
                .background(Palette.assistantPanel)
                // La línea que lo separa de la pantalla: los dos tienen el mismo fondo gris.
                .overlay(alignment: .leading) {
                    Rectangle().fill(Palette.separator).frame(width: 1).ignoresSafeArea()
                }
            } else {
                NavigationStack {
                    content
                        .navigationTitle("Asistente")
                        .inlineTitle()
                        // Solo con el asistente abierto: evita una «X» de más al cerrarlo.
                        .toolbar {
                            if assistant.isOpen {
                                ToolbarItem(placement: .cancellationAction) { closeButton }
                            }
                            if assistant.isOpen && assistant.consented && !assistant.messages.isEmpty {
                                ToolbarItem(placement: .primaryAction) { newConversationButton }
                            }
                        }
                }
            }
        }
        .sheet(isPresented: $assistant.registeringExpense) {
            NavigationStack { ExpenseEditorView() }.editorSheetSizing()
        }
        // «Editar» en una tarjeta de borrador: el editor de siempre, relleno con lo que entendió el asistente.
        .sheet(isPresented: Binding(get: { assistant.editingDraft != nil }, set: { if !$0 { assistant.editingDraft = nil } })) {
            if let id = assistant.editingDraft, let draft = assistant.drafts[id] {
                NavigationStack {
                    switch draft.payload {
                    case .expense(let input):
                        ExpenseEditorView(prefill: input, onSaved: { _ in assistant.markSaved(draft: id) })
                    case .appointment(let input):
                        AppointmentEditorView(prefill: input, onSaved: { _ in assistant.markSaved(draft: id) })
                    case .payment(let payment):
                        if let invoice = payment.invoice { InvoiceDetailView(invoice: invoice) }
                    case .invoice:
                        EmptyView()
                    }
                }
                .editorSheetSizing()
            }
        }
        .sheet(item: $assistant.openingInvoice) { invoice in
            NavigationStack { InvoiceEditorView(editing: invoice) }.editorSheetSizing()
        }
    }

    private var content: some View {
        Group {
            if subscription.isReadOnly {
                locked
            } else if !assistant.consented {
                consent
            } else {
                conversation
            }
        }
        .scrollContentBackground(.hidden)
        .background(panel ? Palette.assistantPanel : Palette.background)
    }

    /// Cabecera del panel: el símbolo y «Asistente» a la izquierda; conversación nueva y cerrar a la derecha.
    private var panelHeader: some View {
        HStack(spacing: 10) {
            AssistantMark(size: 22)
            Text("Asistente").font(.headline).foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            if assistant.consented && !assistant.messages.isEmpty {
                newConversationButton.labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
            }
            closeButton.labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
    }

    private var closeButton: some View {
        Button { assistant.isOpen = false } label: { Label("Cerrar el asistente", systemImage: "xmark") }
            .help(Text("Cerrar el asistente"))
    }

    private var newConversationButton: some View {
        // También con una pregunta en curso: la deja (revisión del 9-dic).
        Button { assistant.reset() } label: { Label("Conversación nueva", systemImage: "square.and.pencil") }
            .help(Text("Conversación nueva"))
    }

    // MARK: Conversación

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if assistant.messages.isEmpty { start } else {
                        ForEach(assistant.messages) { message in
                            AssistantBubbleRow(message: message).id(message.id)
                        }
                        if assistant.isWorking {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Pensando…").font(.subheadline).foregroundStyle(Palette.ink2)
                            }
                            .id("pensando")
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .padding(Metrics.gutter)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: assistant.messages.count) {
                if let last = assistant.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .top) } }
            }
            .onChange(of: assistant.isWorking) {
                if assistant.isWorking { withAnimation { proxy.scrollTo("pensando", anchor: .bottom) } }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            // Una pregunta puesta desde fuera («Pregúntale al asistente» de un aviso o de una notificación).
            .task(id: assistant.pendingDraft) {
                guard let text = assistant.pendingDraft else { return }
                draft = text
                assistant.pendingDraft = nil
                composing = true
            }
            #if DEBUG
            // `-qa.asistentePregunta "texto"`: la pregunta se hace sola al abrir (capturas, sin teclear). Solo Debug.
            .task {
                guard !AssistantState.askedQAQuestion, assistant.messages.isEmpty,
                      let question = UserDefaults.standard.string(forKey: "qa.asistentePregunta"), !question.isEmpty else { return }
                AssistantState.askedQAQuestion = true
                assistant.ask(question, context: context, basis: basis)
            }
            #endif
        }
    }

    private var start: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 6) {
                AssistantMark(size: 52)
                Text("¿En qué te ayudo?").font(.title2.bold()).foregroundStyle(Palette.ink)
                Text("Pregunta por tus números, busca algo o registra con una frase.")
                    .font(.subheadline).foregroundStyle(Palette.ink2).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 24)
            if !connectivity.isOnline {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "wifi.slash").foregroundStyle(Palette.warning).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sin conexión").font(.subheadline.weight(.semibold))
                        Text("El asistente necesita internet. Tus libros siguen aquí y puedes registrar a mano.")
                            .font(.footnote).foregroundStyle(Palette.ink2)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.warningWash, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            VStack(spacing: 8) {
                ForEach(AssistantSuggestion.allCases) { suggestion in
                    Button { assistant.ask(suggestion, context: context, basis: basis) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: suggestion.systemImage).foregroundStyle(Palette.brand).frame(width: 24)
                            Text(suggestion.title).foregroundStyle(Palette.ink)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            // Con la conversación empezada, las sugerencias siguen a mano encima del campo.
            if !assistant.messages.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(AssistantSuggestion.allCases) { suggestion in
                            Button { assistant.ask(suggestion, context: context, basis: basis) } label: {
                                Label(suggestion.title, systemImage: suggestion.systemImage)
                                    .font(.subheadline)
                                    .padding(.horizontal, 12).frame(minHeight: 36)
                                    .background(Palette.surface, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Palette.ink)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
            // Más largo de lo que acepta el servidor: se dice antes de enviar (si no, «No pude contestar» una y otra vez).
            if let tooLong {
                Text(tooLong)
                    .font(.footnote).foregroundStyle(Palette.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
            HStack(spacing: 8) {
                TextField("Mensaje para el asistente", text: $draft, prompt: Text("Pregunta o pide algo…"), axis: .vertical)
                    .lineLimit(1...4)
                    .focused($composing)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.leading, 16)
                    .padding(.vertical, 10)
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                        .foregroundStyle(canSend ? Palette.brand : Palette.ink2)
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Enviar")
                .padding(.trailing, 8)
            }
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.vertical, 8)
    }

    private var canSend: Bool {
        !assistant.isWorking && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && tooLong == nil
    }

    private var tooLong: String? { AssistantState.tooLongWarning(draft) }

    private func send() {
        guard canSend else { return }
        assistant.ask(draft, context: context, basis: basis)
        draft = ""
    }

    // MARK: Permiso y solo lectura

    /// Permiso la primera vez (canvas `AsistentePermiso`; regla 5.1.2(i) de Apple): qué se envía, a quién y que no se guarda.
    private var consent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(spacing: 8) {
                    AssistantMark(size: 52)
                    Text("Antes de empezar").font(.title2.bold())
                    Text("El asistente usa inteligencia artificial para contestar. Esto pasa con tus datos cada vez que preguntas:")
                        .font(.subheadline).foregroundStyle(Palette.ink2).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                RowGroup(dividerInset: 16 + 30 + 12) {
                    // Lo que de verdad sale con las herramientas (`AssistantTools.run`, `AssistantDrafts`): no solo cifras,
                    // también nombres, números de factura, notas y citas (revisión del 9-dic; la política lo detalla).
                    consentRow("paperplane", Palette.blue, "Qué se envía", "Tu pregunta y lo que el asistente pida de tus libros para contestarla: cifras y, si hace falta, nombres de clientes y proveedores, números de factura, notas y citas.")
                    consentRow("server.rack", Palette.indigo, "A quién", "A Anthropic, la empresa que hace el modelo de IA, a través del servidor de Chirogra.")
                    // Ni la pregunta ni lo que sale de los libros; el uso de cada mes sí se cuenta (la política lo dice).
                    consentRow("checkmark.shield", Palette.green, "No se guarda", "Chirogra no guarda tu pregunta ni lo que se envía de tus libros, y Anthropic no lo usa para entrenar sus modelos.")
                }
                Link("Leer la política de privacidad", destination: URL(string: String(localized: "https://chirogra.com/privacidad/"))!)
                    .font(.subheadline).frame(maxWidth: .infinity)
                VStack(spacing: 8) {
                    Button("Aceptar y empezar") { withAnimation { assistant.consented = true } }.buttonStyle(PrimaryButtonStyle())
                    Button("Ahora no") { assistant.isOpen = false }.buttonStyle(.plain).foregroundStyle(Palette.brand).frame(minHeight: 44)
                }
            }
            .padding(Metrics.gutter)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
    }

    private func consentRow(_ symbol: String, _ color: Color, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            IconTile(systemImage: symbol, foreground: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                Text(detail).font(.subheadline).foregroundStyle(Palette.ink2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    /// Libros en solo lectura (canvas `AsistenteSoloLectura`).
    private var locked: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock").font(.system(size: 40)).foregroundStyle(Palette.ink2).accessibilityHidden(true)
            Text("El asistente necesita una suscripción activa").font(.title3.bold()).multilineTextAlignment(.center)
            Text("Tus libros están en solo lectura: puedes verlos y exportarlos, pero no preguntar ni registrar con el asistente.")
                .font(.subheadline).foregroundStyle(Palette.ink2).multilineTextAlignment(.center)
            Button("Reactivar suscripción") { assistant.isOpen = false; subscription.showsPaywall = true }
                .buttonStyle(PrimaryButtonStyle()).padding(.top, 8)
            Button("Ahora no") { assistant.isOpen = false }.buttonStyle(.plain).foregroundStyle(Palette.brand).frame(minHeight: 44)
        }
        .padding(32)
        .frame(maxWidth: 520, maxHeight: .infinity)
    }
}

/// Un mensaje: la pregunta a la derecha en una burbuja de Tinta; la respuesta a la izquierda, en texto o en tarjeta.
private struct AssistantBubbleRow: View {
    let message: AssistantMessage

    var body: some View {
        switch message.role {
        case .user:
            if case .text(let text) = message.content {
                Text(text)
                    .foregroundStyle(Palette.onBrandFill)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Palette.brandFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, 48)
            }
        case .assistant:
            AssistantAnswer(content: message.content).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Las respuestas con cifras en el estilo de la app (canvas `AsistenteRespuesta`): cifra grande o tabla corta, e «Ir a…».
private struct AssistantAnswer: View {
    let content: AssistantContent

    var body: some View {
        switch content {
        case .text(let text):
            // Las respuestas del modelo traen negritas y listas cortas en Markdown.
            AssistantMarkdown(text: text)
        case let .profit(income, expenses, net, period):
            VStack(alignment: .leading, spacing: 8) {
                Text("Del \(period.start.dayMonth) al \(period.end.dayMonth) llevas:").foregroundStyle(Palette.ink)
                card {
                    Text("Ganancia").font(.subheadline).foregroundStyle(Palette.ink2)
                    Text(net.money).font(.amount(34)).foregroundStyle(net < 0 ? Palette.negative : Palette.brand)
                    HStack(spacing: 16) {
                        Text("Ingresos \(Text(income.money).foregroundStyle(Palette.income))")
                        Text("Gastos \(Text(expenses.money).foregroundStyle(Palette.expense))")
                    }
                    .font(.subheadline)
                    goTo(String(localized: "Ver estado de resultados"), item: .report(.income)) { ReportsView(fixedKind: .income) }
                }
            }
        case let .receivables(total, rows, count):
            let overdue = rows.filter(\.isOverdue).count
            VStack(alignment: .leading, spacing: 8) {
                Text(overdue > 0 ? String(localized: "Te deben \(total.money) en \(count) facturas. \(overdue) ya vencieron:")
                                 : String(localized: "Te deben \(total.money) en \(count) facturas."))
                    .foregroundStyle(Palette.ink)
                card {
                    ForEach(rows) { row in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.customer).foregroundStyle(Palette.ink)
                                StatusChip(text: row.status, foreground: row.isOverdue ? Palette.negative : Palette.ink2, compact: true,
                                           dot: row.isOverdue ? Palette.red : Palette.gray)
                            }
                            Spacer()
                            Text(row.amount.money).foregroundStyle(Palette.ink).monospacedDigit()
                        }
                        Divider()
                    }
                    HStack {
                        Text("Total por cobrar").fontWeight(.semibold)
                        Spacer()
                        Text(total.money).fontWeight(.semibold).monospacedDigit()
                    }
                    goTo(String(localized: "Ver Por cobrar"), item: .sales(.invoices)) { SalesView(fixedSegment: .invoices) }
                }
            }
        case .draft(let id):
            AssistantDraftCard(id: id)
        case .screen(let item):
            goTo(String(localized: "Ir a \(AssistantScreens.title(item))"), item: item) { item.destination }
                .padding(.horizontal, 14)
                .background(Palette.surface, in: Capsule())
        case .setAside(let summary):
            VStack(alignment: .leading, spacing: 8) {
                Text("Con tu \(summary.percent) %, para el pago del \(summary.focus.period.due.formatted(.appDateTime.day().month(.wide))):")
                    .foregroundStyle(Palette.ink)
                card {
                    Text("Aparta").font(.subheadline).foregroundStyle(Palette.ink2)
                    Text(summary.focus.toSetAside.money).font(.amount(34)).foregroundStyle(Palette.ink)
                    Text("\(summary.percent) % de \(summary.focus.profit.money) de ganancia este periodo").font(.subheadline).foregroundStyle(Palette.ink2)
                    Text(summary.daysLeft >= 0 ? String(localized: "Faltan \(summary.daysLeft) días. Es una guía, no asesoría fiscal.")
                                               : String(localized: "Es una guía, no asesoría fiscal."))
                        .font(.footnote).foregroundStyle(Palette.ink2)
                    goTo(String(localized: "Ver impuestos estimados"), item: .taxes(.estimated)) { EstimatedTaxView() }
                }
            }
        }
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) { content() }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
    }

    /// «Ir a…»: en el iPad y el Mac abre la sección en la pantalla de al lado; en el iPhone, encima del asistente.
    private func goTo<Destination: View>(_ title: String, item: SidebarItem, @ViewBuilder destination: () -> Destination) -> some View {
        SectionLink(item: item, destination: destination) {
            HStack(spacing: 4) { Text(title); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)) }
                .foregroundStyle(Palette.brand)
                .frame(minHeight: 36)
        }
        .buttonStyle(.plain)
    }
}

/// La tarjeta de un borrador (canvas `AsistenteRespuesta`, «Gasto $85 · Adobe · Software · Tarjeta»): lo que entendió
/// el asistente, lo que falta y «Guardar» o «Editar». Nada se guarda sin pulsar «Guardar».
private struct AssistantDraftCard: View {
    let id: UUID
    @Environment(\.modelContext) private var context
    @State private var assistant = AssistantState.shared

    var body: some View {
        if let draft = assistant.drafts[id] {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: draft.systemImage).foregroundStyle(Palette.brand).accessibilityHidden(true)
                    Text(draft.title).font(.headline).foregroundStyle(Palette.ink)
                    Spacer(minLength: 8)
                    if case .saved = draft.state {
                        StatusChip(text: String(localized: "Guardado"), foreground: Palette.positive, compact: true, dot: Palette.green)
                    }
                }
                VStack(spacing: 6) {
                    ForEach(Array(draft.rows.enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(row.label).foregroundStyle(Palette.ink2)
                            Spacer(minLength: 8)
                            Text(row.value).foregroundStyle(row.value == "—" ? Palette.ink2 : Palette.ink)
                                .multilineTextAlignment(.trailing).monospacedDigit()
                        }
                        .font(.subheadline)
                        .accessibilityElement(children: .combine)
                    }
                }
                if !draft.missing.isEmpty, draft.state == .pending {
                    Text("Para guardar, falta: \(draft.missing.joined(separator: ", ")).")
                        .font(.footnote).foregroundStyle(Palette.warning)
                }
                if case .failed(let message) = draft.state {
                    Text(message).font(.footnote).foregroundStyle(Palette.negative)
                }
                buttons(draft)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        }
    }

    @ViewBuilder
    private func buttons(_ draft: AssistantDraft) -> some View {
        switch draft.state {
        case .saved(let invoiceID):
            if let invoiceID {
                Button("Abrir el borrador") {
                    assistant.openingInvoice = try? Bookkeeper(context: context).fetch(Invoice.self).first { $0.id == invoiceID }
                }
                .buttonStyle(.bordered)
            }
        case .pending, .saving, .failed:
            HStack(spacing: 10) {
                Button {
                    assistant.save(draft: id, context: context)
                } label: {
                    Text(isInvoice(draft) ? "Guardar borrador" : "Guardar").frame(minWidth: 72)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.brand)
                .disabled(!draft.canSave)
                if canEdit(draft) {
                    Button("Editar") { assistant.editingDraft = id }.buttonStyle(.bordered)
                }
            }
            .padding(.top, 2)
        }
    }

    private func isInvoice(_ draft: AssistantDraft) -> Bool {
        if case .invoice = draft.payload { true } else { false }
    }

    /// La factura se corrige al abrir su borrador; un cobro sin factura no tiene dónde corregirse.
    private func canEdit(_ draft: AssistantDraft) -> Bool {
        switch draft.payload {
        case .expense, .appointment: true
        case .payment(let payment): payment.invoice != nil
        case .invoice: false
        }
    }
}

/// La parte principal de una pantalla con inspector propio (sin el inspector): la burbuja del Mac va abajo a la derecha
/// de ella. Se marca justo antes del `.inspector` de la pantalla.
struct AssistantBubbleArea: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = nextValue() ?? value }
}

/// iPhone: la burbuja se esconde al bajar por una lista y vuelve al subir o al volver arriba (`bubbleScrolledAway`;
/// tapaba el importe de la derecha de las filas, decisión del usuario del 5-dic). Vale en todas las pantallas: un gesto
/// de arrastre en la ventana, que no estorba a los demás, mira cuánto se movió la lista que hay debajo del dedo (un
/// `onScrollGeometryChange` en cada pestaña no llegaba a las pantallas que se abren dentro de ella).
enum AssistantBubbleScroll {
    /// Bajando más de 6 pt y ya pasado el principio, se esconde; subiendo más de 6 pt o cerca de arriba, vuelve. Los
    /// saltos pequeños (el rebote, una fila que se redibuja) no cambian nada.
    nonisolated static func scrolledAway(old: CGFloat, new: CGFloat, current: Bool) -> Bool {
        if new <= 24 { return false }
        if new - old > 6 { return true }
        if old - new > 6 { return false }
        return current
    }
}

#if os(iOS)
@MainActor
private final class AssistantScrollWatcher: NSObject, UIGestureRecognizerDelegate {
    static let shared = AssistantScrollWatcher()
    private weak var window: UIWindow?
    private weak var scrollView: UIScrollView?
    private var lastOffset: CGFloat = 0

    func install(in window: UIWindow) {
        guard self.window !== window else { return }
        self.window = window
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.cancelsTouchesInView = false
        pan.delaysTouchesBegan = false
        pan.delaysTouchesEnded = false
        pan.delegate = self
        window.addGestureRecognizer(pan)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            // Con una hoja encima (un editor, el asistente) la burbuja no se ve: lo de la hoja no cuenta.
            guard let window, window.rootViewController?.presentedViewController == nil,
                  let hit = window.hitTest(pan.location(in: window), with: nil) else { scrollView = nil; return }
            scrollView = Self.verticalScrollView(from: hit)
            lastOffset = scrollView.map(Self.offset) ?? 0
        case .changed:
            update()
        case .ended, .cancelled:
            update()
            // El desplazamiento sigue un momento después de soltar: si llega arriba, la burbuja vuelve.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                self?.update()
            }
        default:
            break
        }
    }

    private func update() {
        guard let scrollView else { return }
        let offset = Self.offset(scrollView)
        let state = AssistantState.shared
        let away = AssistantBubbleScroll.scrolledAway(old: lastOffset, new: offset, current: state.bubbleScrolledAway)
        if abs(offset - lastOffset) > 6 || offset <= 24 { lastOffset = offset }
        if away != state.bubbleScrolledAway {
            withAnimation(.snappy(duration: 0.25)) { state.bubbleScrolledAway = away }
        }
    }

    private static func offset(_ scrollView: UIScrollView) -> CGFloat {
        scrollView.contentOffset.y + scrollView.adjustedContentInset.top
    }

    /// La lista que se desplaza en vertical debajo del dedo (se salta las tiras que van de lado).
    private static func verticalScrollView(from view: UIView) -> UIScrollView? {
        var current: UIView? = view
        while let candidate = current {
            if let scroll = candidate as? UIScrollView,
               scroll.contentSize.height + scroll.adjustedContentInset.top + scroll.adjustedContentInset.bottom
                > scroll.bounds.height + 1 {
                return scroll
            }
            current = candidate.superview
        }
        return nil
    }
}

/// Pone el vigilante en la ventana del iPhone (una vez).
private struct AssistantScrollWatcherInstaller: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { Probe() }
    func updateUIView(_ uiView: UIView, context: Context) {}

    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { AssistantScrollWatcher.shared.install(in: window) }
        }
    }
}
#endif

extension View {
    /// En la pantalla de arriba de una pestaña: al abrir otra encima (o volver a ella) la burbuja vuelve, aunque se
    /// hubiera escondido al bajar hasta la fila que la abre.
    func assistantBubbleReturnsOnNavigation() -> some View {
        onDisappear { AssistantState.shared.bubbleScrolledAway = false }
            .onAppear { AssistantState.shared.bubbleScrolledAway = false }
    }

    /// Ver `AssistantBubbleArea`.
    func assistantBubbleArea() -> some View {
        anchorPreference(key: AssistantBubbleArea.self, value: .bounds) { $0 }
    }
}

/// La burbuja y dónde se abre el asistente: en el iPhone, en una hoja, con la burbuja encima de la barra de pestañas;
/// en el iPad y el Mac, en el panel de la derecha (inspector).
struct AssistantPresentation: ViewModifier {
    let compact: Bool
    /// Solo uno de los dos sitios lo pone (la pestaña en el iPhone, la columna de detalle en el iPad y el Mac).
    var enabled = true
    @State private var assistant = AssistantState.shared

    /// `-qa.sinBurbuja 1` (solo Debug): sin la burbuja, para las capturas de la tienda; en el iPhone es como queda la
    /// pantalla al bajar por una lista (la burbuja se esconde), y así no tapa el importe de una fila.
    private var hidesBubble: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "qa.sinBurbuja")
        #else
        false
        #endif
    }

    func body(content: Content) -> some View {
        if !enabled {
            content
        } else if compact {
            content
                .overlay(alignment: .bottomTrailing) {
                    if !hidesBubble { AssistantBubble().padding(.trailing, 20).padding(.bottom, 96) }
                }
                #if os(iOS)
                .background { AssistantScrollWatcherInstaller().frame(width: 0, height: 0).allowsHitTesting(false) }
                #endif
                .sheet(isPresented: $assistant.isOpen) { AssistantView() }
        } else {
            content
                #if os(iOS)
                .overlay(alignment: .bottomTrailing) {
                    if !hidesBubble { AssistantBubble().padding(.trailing, 24).padding(.bottom, 24) }
                }
                #else
                // En el Mac, abajo a la derecha de la parte principal de la pantalla: con el inspector de la pantalla
                // abierto, a su izquierda (encima tapaba sus botones de abajo, como «Abrir factura» en Inicio).
                .overlayPreferenceValue(AssistantBubbleArea.self) { area in
                    GeometryReader { proxy in
                        let rect = area.map { proxy[$0] } ?? CGRect(origin: .zero, size: proxy.size)
                        if !hidesBubble {
                            AssistantBubble()
                                .padding(20)
                                .frame(width: max(rect.maxX, 0), height: max(rect.maxY, 0), alignment: .bottomTrailing)
                        }
                    }
                }
                #endif
                // ⌘K abre y cierra el asistente (iPad con teclado y Mac; plan de la 1.4, decisión del 26-nov).
                .background {
                    Button("Asistente") { assistant.isOpen.toggle() }
                        .keyboardShortcut("k", modifiers: .command)
                        .hidden()
                }
                .inspector(isPresented: $assistant.isOpen) {
                    AssistantView(panel: true).inspectorColumnWidth(min: 340, ideal: 380, max: 480)
                }
        }
    }
}
