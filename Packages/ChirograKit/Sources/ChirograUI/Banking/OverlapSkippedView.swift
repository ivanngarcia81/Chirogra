import ChirograCore
import ChirograData
import SwiftData
import SwiftUI

// MARK: - Saltados por repetidos (revisión externa del 10-dic, 3)

/// Lo que un banco no trajo al volver a conectarlo porque coincidía en día e importe con lo que la cuenta ya tenía de
/// otro banco o de un archivo (`Bookkeeper.droppingOverlap`). Casi siempre era el mismo movimiento, pero no siempre (el
/// archivo tenía «Starbucks» de $5 y el banco solo trae «Uber» de $5 ese día): aquí se ve y cada uno se puede traer a
/// «Por revisar» (`Bookkeeper.restoreOverlapSkipped`). Página en el iPhone y el iPad (desde el detalle del banco) y hoja
/// en el Mac (desde el inspector de «Bancos conectados»).
struct OverlapSkippedList: View {
    let connection: BankConnection
    @Environment(\.modelContext) private var modelContext
    @CompanyQuery(filter: #Predicate<BankTransaction> { $0.accountID == nil }) private var marks: [BankTransaction]
    @CompanyQuery(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @CompanyQuery(sort: \BankConnection.connectedAt) private var connections: [BankConnection]
    @CompanyQuery(sort: \Account.code) private var accounts: [Account]
    @State private var restoring: BankTransaction?
    @State private var errorMessage: String?

    var body: some View {
        let skipped = BankFeedRules.overlapSkipped(of: connection, feeds: feeds, connections: connections, marks: marks)
        let names = Dictionary(accounts.map { ($0.id, $0.maskedName) }, uniquingKeysWith: { first, _ in first })
        List {
            #if os(macOS)
            Section { rows(skipped, names: names) }
            // En la lista del Mac, el pie de una sección sale en una sola línea y cortado: la explicación va como fila.
            Section {
                Text("Al volver a conectar \(connection.institutionName), no entró lo que coincidía en día e importe con lo que la cuenta ya tenía de otro banco o de un archivo. Si alguno no estaba en tus libros, haz clic en él para traerlo a «Por revisar».")
                    .font(.footnote).foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            #else
            Section {
                rows(skipped, names: names)
            } footer: {
                Text("Al volver a conectar \(connection.institutionName), no entró lo que coincidía en día e importe con lo que la cuenta ya tenía de otro banco o de un archivo. Si alguno no estaba en tus libros, tócalo para traerlo a «Por revisar».")
            }
            #endif
        }
        .groupedList()
        .padReadingList(PadReading.detail)
        .screenBackground()
        .navigationTitle("Saltados por repetidos")
        .inlineTitle()
        .confirmationDialog(Text("¿Traer «\(restoring?.shownTitle ?? "")» a «Por revisar»?"),
                            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
                            titleVisibility: .visible, presenting: restoring) { mark in
            Button("Traer a Por revisar") { restore(mark) }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Entra en «Por revisar» como un movimiento más del banco. Si ya estaba en tus libros, quedará repetido: exclúyelo allí.")
        }
        .failureAlert($errorMessage)
        #if DEBUG
        // `-qa.bancoSaltados 2`: la pregunta de traer el primero.
        .task {
            guard QABanking.skippedStep >= 2 else { return }
            try? await Task.sleep(for: .seconds(1))
            restoring = BankFeedRules.overlapSkipped(of: connection, feeds: feeds, connections: connections, marks: marks).first
        }
        #endif
    }

    @ViewBuilder private func rows(_ skipped: [BankTransaction], names: [UUID: String]) -> some View {
        if skipped.isEmpty {
            Text("No queda ningún movimiento saltado.").foregroundStyle(Palette.ink2)
        }
        ForEach(skipped) { mark in
            Button { restoring = mark } label: {
                OverlapSkippedRow(mark: mark, accountName: mark.categoryAccountID.flatMap { names[$0] })
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .swipeActions {
                Button("Traer a Por revisar", systemImage: "tray.and.arrow.down") { restoring = mark }
                    .tint(Palette.indigo)
            }
            .contextMenu {
                Button("Traer a Por revisar", systemImage: "tray.and.arrow.down") { restoring = mark }
            }
        }
    }

    private func restore(_ mark: BankTransaction) {
        SubscriptionStore.shared.whenWritable {
            do {
                try Bookkeeper(context: modelContext).restoreOverlapSkipped(mark)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// Un movimiento saltado: el comercio, el importe y «3 dic 2026 · Checking ••0000».
private struct OverlapSkippedRow: View {
    let mark: BankTransaction
    let accountName: String?

    var body: some View {
        HStack(spacing: 12) {
            MerchantPlate(transaction: mark)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: mark.shownTitle).lineLimit(1).foregroundStyle(Palette.ink)
                    Spacer(minLength: 8)
                    Text(verbatim: mark.signedAmount).monospacedDigit().foregroundStyle(mark.amountColor).fixedSize()
                }
                Text(verbatim: detail).font(MasterRowColors.detailFont).foregroundStyle(Palette.ink2).lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("Traer a Por revisar"))
    }

    private var detail: String {
        let date = mark.date.formatted(.appDateTime.day().month(.abbreviated).year())
        return accountName.map { "\(date) · \($0)" } ?? date
    }
}

extension OverlapSkippedList {
    /// Para abrirla con `NavigationLink`: creada una sola vez mientras sea el mismo banco (`StablePage`, como el detalle
    /// del banco: sus `@CompanyQuery` no vuelven a leer cada vez que la pantalla de detrás se rehace).
    static func page(_ connection: BankConnection) -> some View {
        StablePage(key: connection.id) { OverlapSkippedList(connection: connection) }.equatable()
    }
}
