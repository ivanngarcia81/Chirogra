import ChirograCore
import ChirograData
import PDFKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - «Extracto de noviembre» en la conciliación (canvas «Chirogra — 1.5», página 3: `Conciliar`,
// `ConciliarBajado`, `ConciliarSinExtracto`, `iPadConciliar`)
//
// Con el banco conectado (y la sesión de quien lo conectó), «Bajar el extracto de noviembre» se lo pide al banco por
// Plaid: cobra cada extracto, así que solo cuando la persona lo pide (`BankServer.statement`). Plaid tarda unos
// segundos en sacarlo; mientras, la app pregunta sin volver a pedirlo. El PDF queda en los libros
// (`BankStatementDocument`), en esta conciliación y en el paquete del contador. Si el banco no los da, o la cuenta
// entra por archivo, se adjunta el PDF bajado de la web del banco.

enum BankStatementPhase: Equatable {
    case idle
    case fetching
    /// Plaid sigue sacándolo después de un minuto: queda pedido.
    case slow
    /// Plaid terminó y el banco aún no lo publica.
    case notYet
    case failed
    /// El banco se conectó antes de los extractos: falta dar permiso en la ventana de Plaid.
    case needsPermission
    case notOffered
    case offline
    case noPlan
    /// Revisión 3: llegó a un tope de extractos (no es un fallo del banco; volver a pedirlo ahora no sirve): el de 30
    /// días de este banco (`.statementsLimit`), el de 30 días por persona (`.monthlyLimit`) o el de la prueba gratis
    /// (`.trialLimit`).
    case limitReached(BankServerError)
}

struct ReconciliationStatementSection: View {
    let account: Account
    /// El cierre del extracto que se concilia.
    let closing: Date
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery(sort: \BankStatementDocument.periodEnd, order: .reverse) private var documents: [BankStatementDocument]
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \BankConnection.connectedAt) private var connections: [BankConnection]
    @State private var sync = BankFeedSync.shared
    @State private var phase: BankStatementPhase = .idle
    @State private var attaching = false
    @State private var previewURL: URL?
    @State private var givingPermission: BankConnection?
    @State private var removing: BankStatementDocument?
    @State private var errorMessage: String?
    @State private var pages: [UUID: Int] = [:]

    private var books: Bookkeeper { Bookkeeper(context: modelContext) }

    /// Los libros de la empresa de la cuenta, fijos: bajar el extracto tarda hasta un minuto y, si entretanto se cambiaba
    /// de empresa, se guardaba en la otra (y al pedirlo otra vez, Plaid lo cobraba de nuevo; revisión 3).
    private func accountBooks() -> Bookkeeper {
        BankFeedSync.pinned(books, to: account)
    }

    private var document: BankStatementDocument? {
        documents.first { $0.accountID == account.id && Calendar.current.isDate($0.periodEnd, equalTo: closing, toGranularity: .month) }
    }

    /// El banco conectado de la cuenta (aunque este aparato no pueda pedirle nada).
    private var connected: (feed: BankFeed, connection: BankConnection)? {
        guard let feed = BankFeedRules.feed(for: account.id, feeds: feeds, connections: connections),
              let connection = connections.first(where: { $0.id == feed.connectionID && $0.status != .disconnected })
        else { return nil }
        return (feed, connection)
    }

    /// El banco al que este aparato puede pedirle el extracto: lo conectó esta cuenta de Chirogra.
    private var bank: (feed: BankFeed, connection: BankConnection)? {
        guard let connected, sync.access(to: connected.connection) == .full else { return nil }
        return connected
    }

    private var bankName: String { connected?.connection.institutionName ?? String(localized: "Tu banco") }
    private var month: String { closing.formatted(.appDateTime.month(.wide)) }
    private var title: String { String(localized: "Extracto de \(month)") }

    var body: some View {
        content
            .fileImporter(isPresented: $attaching, allowedContentTypes: [.pdf]) { result in
                guard case .success(let url) = result else { return }
                attach(url)
            }
            .quickLookPreview($previewURL)
            .sheet(item: $givingPermission, onDismiss: { Task { await download(request: true) } }) { connection in
                BankConnectFlow(statementsFor: connection)
            }
            .confirmationDialog("¿Quitar el extracto?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible, presenting: removing) { document in
                Button("Quitar", role: .destructive) { act { try books.deleteBankStatement(document) } }
                Button("Cancelar", role: .cancel) {}
            } message: { _ in
                Text("La conciliación no cambia; solo se borra el PDF.")
            }
            .failureAlert($errorMessage)
            .task(id: closing) { await resumeIfPending() }
    }

    @ViewBuilder
    private var content: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 6) {
            MacInspectorSection(title: title) { rows }
            Text(verbatim: note).font(.footnote).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        }
        #else
        Section {
            rows
        } header: {
            SectionLabel(text: title)
        } footer: {
            Text(verbatim: note)
        }
        #endif
    }

    @ViewBuilder
    private var rows: some View {
        if let document {
            documentRow(document)
            HStack(spacing: 6) {
                StatusDot(color: Palette.green)
                Text("En el paquete del contador de \(month)")
            }
            .font(.subheadline)
            .foregroundStyle(Palette.positive)
            .frame(minHeight: 32, alignment: .leading)
        } else {
            switch phase {
            case .idle:
                if bank != nil {
                    actionRow(String(localized: "Bajar el extracto de \(month)"), systemImage: "arrow.down.doc") {
                        Task { await download(request: true) }
                    }
                } else {
                    attachRow
                }
            case .fetching:
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).frame(width: 26)
                    Text("Pidiendo el extracto a \(bankName)…").foregroundStyle(Palette.ink2)
                }
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityElement(children: .combine)
            case .slow:
                message(dot: Palette.gray, status: String(localized: "Sigue en camino"), title: nil,
                        body: String(localized: "\(bankName) está tardando. Queda pedido: vuelve en unos minutos."))
                actionRow(String(localized: "Comprobar otra vez"), systemImage: "arrow.clockwise") { Task { await download(request: false) } }
            case .notYet:
                message(dot: Palette.gray, status: String(localized: "Aún no está"),
                        title: String(localized: "\(bankName) todavía no tiene el extracto de \(month)"),
                        body: String(localized: "Suele salir unos días después del cierre. Prueba más tarde o adjunta el PDF."))
                actionRow(String(localized: "Intentar otra vez"), systemImage: "arrow.clockwise") { Task { await download(request: true) } }
                attachRow
            case .failed:
                message(dot: Palette.red, status: String(localized: "No se pudo bajar"), title: nil,
                        body: String(localized: "\(bankName) no respondió. El extracto sigue disponible; prueba otra vez en unos minutos."),
                        bad: true)
                actionRow(String(localized: "Intentar otra vez"), systemImage: "arrow.clockwise") { Task { await download(request: true) } }
                attachRow
            case .needsPermission:
                message(dot: Palette.orange, status: String(localized: "Falta tu permiso"),
                        title: String(localized: "\(bankName) se conectó antes de los extractos"),
                        body: String(localized: "Para pedírselos, da permiso una vez en la ventana de Plaid. Tus movimientos no cambian."))
                actionRow(String(localized: "Dar permiso para extractos"), systemImage: "checkmark.shield") {
                    givingPermission = bank?.connection
                }
                attachRow
            case .notOffered:
                message(dot: Palette.gray, status: String(localized: "Sin extracto por aquí"),
                        title: String(localized: "\(bankName) no entrega extractos a Chirogra"),
                        body: String(localized: "Algunos bancos no los comparten. Bájalo en la web de tu banco y adjúntalo: queda igual en esta conciliación y en el paquete del contador."))
                attachRow
            case .offline:
                message(dot: Palette.red, status: String(localized: "Sin conexión"), title: nil,
                        body: String(localized: "No hay internet ahora. Inténtalo otra vez cuando vuelva."), bad: true)
                actionRow(String(localized: "Intentar otra vez"), systemImage: "arrow.clockwise") { Task { await download(request: true) } }
                attachRow
            case .noPlan:
                message(dot: Palette.gray, status: String(localized: "Sin plan con banco"), title: nil,
                        body: String(localized: "Pedir el extracto al banco va con Chirogra + Bank. Puedes adjuntar el PDF."))
                attachRow
            case .limitReached(let error):
                // Sin «Intentar otra vez»: hasta dentro de unos días (o hasta que empiece la suscripción) daría lo mismo.
                message(dot: Palette.orange, status: BankStatementLimit.status(for: error), title: nil,
                        body: BankText.message(for: error))
                attachRow
            }
        }
    }

    /// La nota de abajo, según cómo va (canvas `Conciliar`, `NOTA`).
    private var note: String {
        if document != nil { return String(localized: "Tócalo para verlo o compartirlo.") }
        switch phase {
        case .idle:
            return bank != nil
                ? String(localized: "Chirogra se lo pide a \(bankName). El PDF queda en esta conciliación y entra en el paquete del contador.")
                : String(localized: "Adjunta el PDF que bajes de la web de tu banco: queda en esta conciliación y en el paquete del contador.")
        case .fetching: return String(localized: "Suele tardar unos segundos.")
        case .failed, .offline: return String(localized: "También puedes adjuntar el PDF que bajes de la web de tu banco.")
        default: return String(localized: "Sin el extracto también puedes terminar la conciliación.")
        }
    }

    // MARK: Filas

    private func documentRow(_ document: BankStatementDocument) -> some View {
        Button { preview(document) } label: {
            HStack(spacing: 12) {
                PDFThumbnail()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Extracto · \(closing.formatted(.appDateTime.month(.wide).year()))")
                        .foregroundStyle(Palette.ink).lineLimit(1)
                    Text(verbatim: detail(of: document)).font(.footnote).foregroundStyle(Palette.ink2).lineLimit(1)
                }
                Spacer(minLength: 4)
                #if os(iOS)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.chevron)
                #endif
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Ver el extracto", systemImage: "doc.text.magnifyingglass") { preview(document) }
            Button("Quitar el extracto", systemImage: "trash", role: .destructive) { removing = document }
        }
        #if os(iOS)
        .swipeActions {
            Button("Quitar", role: .destructive) { removing = document }
        }
        #endif
        .task(id: document.id) {
            guard pages[document.id] == nil, let data = document.data else { return }
            pages[document.id] = PDFDocument(data: data)?.pageCount ?? 0
        }
        .accessibilityHint(Text("Abre el PDF"))
    }

    /// «PDF · 4 páginas · Ribera Bank · hoy» (adjuntado: «PDF · 4 páginas · adjuntado · 3 dic»).
    private func detail(of document: BankStatementDocument) -> String {
        var parts = ["PDF"]
        if let count = pages[document.id], count > 0 {
            parts.append(count == 1 ? String(localized: "1 página") : String(localized: "\(count) páginas"))
        }
        parts.append(document.plaidStatementID.isEmpty ? String(localized: "adjuntado") : bankName)
        parts.append(Calendar.current.isDateInToday(document.createdAt) ? String(localized: "hoy") : document.createdAt.dayMonth)
        return parts.joined(separator: " · ")
    }

    private var attachRow: some View {
        actionRow(String(localized: "Adjuntar el PDF del extracto"), systemImage: "paperclip") { attaching = true }
    }

    private func actionRow(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage).frame(width: 26)
                Text(title)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Palette.brand)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// El aviso de un caso (canvas `ConciliarSinExtracto` y el de error): el estado con su punto, una línea en negrita y
    /// la explicación.
    private func message(dot: Color, status: String, title: String?, body: String, bad: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                StatusDot(color: dot)
                Text(verbatim: status)
            }
            .font(.subheadline)
            .foregroundStyle(bad ? Palette.negative : Palette.ink2)
            if let title {
                Text(verbatim: title).font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: body).font(.subheadline).foregroundStyle(Palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    // MARK: Acciones

    /// «2026-11-30»: el cierre en el calendario de la persona.
    private var closingText: String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: closing)
        return String(format: "%04d-%02d-%02d", parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)
    }

    /// Lo pedido a Plaid y aún sin respuesta, por cuenta y mes (para seguir preguntando al volver a la pantalla).
    private var pendingKey: String { "banca.extractoPedido.\(account.id.uuidString).\(closingText.prefix(7))" }

    private func resumeIfPending() async {
        #if DEBUG
        if let forced = QABankStatement.phase { phase = forced; return }
        // `-qa.extracto bajar`: pulsa «Bajar el extracto» al abrir (contra el sandbox).
        if QABankStatement.downloads, document == nil, bank != nil {
            try? await Task.sleep(for: .seconds(1.5))
            await download(request: true)
            return
        }
        #endif
        guard document == nil, bank != nil, phase == .idle,
              let asked = UserDefaults.standard.object(forKey: pendingKey) as? Date,
              Date.now.timeIntervalSince(asked) < 10 * 60 else { return }
        await download(request: false)
    }

    private func download(request: Bool) async {
        guard let bank, document == nil else { return }
        let books = accountBooks()
        let account = account
        phase = .fetching
        do {
            var reply = try await BankServer.statement(serverID: bank.connection.serverID, plaidAccountID: bank.feed.plaidAccountID,
                                                       closing: closingText, request: request)
            // Plaid lo saca en unos segundos: se pregunta cada 3, hasta un minuto, sin volver a pedirlo.
            var waited = 0
            while case .requesting = reply, waited < 60 {
                UserDefaults.standard.set(Date.now, forKey: pendingKey)
                try await Task.sleep(for: .seconds(3))
                waited += 3
                reply = try await BankServer.statement(serverID: bank.connection.serverID, plaidAccountID: bank.feed.plaidAccountID,
                                                       closing: closingText, request: false)
            }
            if case .requesting = reply { phase = .slow; return }
            UserDefaults.standard.removeObject(forKey: pendingKey)
            switch reply {
            case .ready(let id, let pdf):
                let name = String(localized: "Extracto") + " \(account.maskedName) \(closingText.prefix(7)).pdf"
                try books.saveBankStatement(accountID: account.id, feedID: bank.feed.id, plaidStatementID: id, periodEnd: closing,
                                            filename: name, data: pdf)
                phase = .idle
            case .requesting: phase = .slow
            case .notYet: phase = .notYet
            case .failed: phase = .failed
            case .needsPermission: phase = .needsPermission
            case .notOffered: phase = .notOffered
            }
        } catch is CancellationError {
            phase = .idle
        } catch let error as BankServerError {
            switch error {
            case .offline: phase = .offline
            case .noPlan: phase = .noPlan
            case .statementsLimit, .monthlyLimit, .trialLimit: phase = .limitReached(error)
            default: phase = .failed
            }
        } catch {
            phase = .idle
            errorMessage = error.localizedDescription
        }
    }

    private func attach(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        act {
            let data = try Data(contentsOf: url)
            try accountBooks().saveBankStatement(accountID: account.id, feedID: connected?.feed.id, periodEnd: closing,
                                        filename: url.lastPathComponent, data: data)
            phase = .idle
        }
    }

    private func preview(_ document: BankStatementDocument) {
        guard let data = document.data else { return }
        let folder = FileManager.default.temporaryDirectory.appending(path: document.id.uuidString, directoryHint: .isDirectory)
        let name = AccountantPackageWriter.safeName(String(localized: "Extracto") + " \(account.maskedName) \(closingText.prefix(7)).pdf")
        let url = folder.appending(path: name)
        act {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url)
            previewURL = url
        }
    }

    private func act(_ body: () throws -> Void) {
        do { try body() } catch { errorMessage = error.localizedDescription }
    }
}

/// La etiqueta corta del estado del extracto cuando se llegó a un tope.
enum BankStatementLimit {
    static func status(for error: BankServerError) -> String {
        switch error {
        case .statementsLimit: String(localized: "Tope de este banco")
        case .trialLimit: String(localized: "Tope de la prueba")
        default: String(localized: "Tope de extractos")
        }
    }
}

/// La hoja con «PDF» del canvas (`ConciliarBajado`).
private struct PDFThumbnail: View {
    var body: some View {
        VStack(spacing: 3) {
            Spacer(minLength: 0)
            Capsule().fill(Palette.chevron).frame(width: 18, height: 2)
            Capsule().fill(Palette.chevron).frame(width: 18, height: 2)
            Text(verbatim: "PDF").font(.system(size: 8, weight: .bold)).tracking(0.3).foregroundStyle(Palette.red)
        }
        .padding(.bottom, 5)
        .frame(width: 34, height: 44)
        .background(Palette.surface2, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.separator, lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

#if DEBUG
/// `-qa.extracto bajando|lento|noEsta|error|permiso|noDa|sinInternet|sinPlan|tope|topeBanco|topePrueba`: la sección en
/// ese caso (capturas); `-qa.extracto bajar`, lo pide al banco al abrir.
enum QABankStatement {
    static var downloads: Bool { UserDefaults.standard.string(forKey: "qa.extracto") == "bajar" }

    static var phase: BankStatementPhase? {
        switch UserDefaults.standard.string(forKey: "qa.extracto") {
        case "bajando": .fetching
        case "lento": .slow
        case "noEsta": .notYet
        case "error": .failed
        case "permiso": .needsPermission
        case "noDa": .notOffered
        case "sinInternet": .offline
        case "sinPlan": .noPlan
        case "tope": .limitReached(.monthlyLimit)
        case "topeBanco": .limitReached(.statementsLimit)
        case "topePrueba": .limitReached(.trialLimit)
        default: nil
        }
    }
}
#endif
