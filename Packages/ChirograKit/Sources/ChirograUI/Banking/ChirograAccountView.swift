import ChirograCore
import ChirograData
import StoreKit
import SwiftData
import SwiftUI

// MARK: - Ajustes › Cuenta de Chirogra (canvas «Chirogra — 1.5», `Cuenta`)

/// «N de 10 bancos» solo con un plan que trae el banco: sin él no hay tope que contar (QA del 8-dic).
enum BankPlanCount {
    static func shows(_ subscription: SubscriptionStore) -> Bool {
        subscription.includesBank || subscription.status == .notConfigured || subscription.status == .unknown
    }
}

/// Solo si se inició sesión (para el banco): con qué Apple ID, el plan, los bancos conectados, cerrar sesión en este
/// aparato y borrar la cuenta (lo exigen Apple y Plaid: desconecta todos los bancos y borra la cuenta; los libros no se
/// tocan).
struct ChirograAccountView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var account = ChirograAccount.shared
    @State private var sync = BankFeedSync.shared
    @State private var subscription = SubscriptionStore.shared
    /// Los de todas las empresas: la cuenta de Chirogra, el tope de bancos y «Borrar la cuenta» son por persona, no por
    /// empresa (revisión 3: contaba y desconectaba solo los de la empresa abierta).
    @Query(sort: \BankConnection.connectedAt) private var connections: [BankConnection]
    @Query(sort: \BankFeed.createdAt) private var feeds: [BankFeed]
    @State private var showsPlans = false
    @State private var asksDelete = false
    @State private var working = false
    @State private var errorMessage: String?

    private var device: String { ChirograAccount.deviceKind }

    private var banks: [BankConnection] { connections.filter { $0.status != .disconnected && sync.isMine($0) } }
    private var limit: Int { subscription.plan == .accountant ? 25 : 10 }

    /// «Bancos conectados · 2 de 10» solo con un plan que trae el banco: sin él no hay tope que contar, y «0 de 10»
    /// confundía (QA del 8-dic).
    private var banksHeader: String {
        BankPlanCount.shows(subscription) ? String(localized: "Bancos conectados · \(banks.count) de \(limit)")
            : String(localized: "Bancos conectados")
    }

    /// El correo oculto de Apple («…@privaterelay.appleid.com») no se enseña tal cual.
    private var hiddenEmail: Bool {
        let email = account.session?.email ?? ""
        return email.isEmpty || email.hasSuffix("privaterelay.appleid.com")
    }

    #if os(macOS)
    @Environment(\.openSidebarItem) private var openSidebarItem
    #endif

    var body: some View {
        content
            .failureAlert($errorMessage)
            .alert("¿Borrar tu cuenta de Chirogra?", isPresented: $asksDelete) {
                Button("Borrar la cuenta", role: .destructive) { Task { await deleteAccount() } }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text(banks.count == 1
                     ? String(localized: "Se desconecta tu banco y se borra la cuenta. Tus libros siguen en tu iCloud. La suscripción no se cancela sola: se cancela en los ajustes de tu Apple ID.")
                     : String(localized: "Se desconectan tus \(banks.count) bancos y se borra la cuenta. Tus libros siguen en tu iCloud. La suscripción no se cancela sola: se cancela en los ajustes de tu Apple ID."))
            }
            .sheet(isPresented: $showsPlans) {
                BankPlansSheet(origin: .settings) { showsPlans = false }
            }
    }

    @ViewBuilder
    private var content: some View {
        #if os(macOS)
        macContent
        #else
        list
        #endif
    }

    #if os(macOS)
    /// Mac (canvas `MacCuenta`): las tarjetas de Ajustes, con los botones a la derecha de cada fila.
    private var macContent: some View {
        SettingsForm {
            SettingsSection(plain: true) {
                Text("Solo sirve para el banco conectado. Tus libros no viven aquí: están en tu iCloud.")
                    .font(.subheadline).foregroundStyle(Palette.ink2)
            }
            SettingsSection {
                HStack(spacing: 12) {
                    IconTile(systemImage: "apple.logo", foreground: Palette.ink, symbol: Palette.surface)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: hiddenEmail ? String(localized: "Correo oculto de Apple") : (account.session?.email ?? ""))
                            .foregroundStyle(Palette.ink)
                        Text(verbatim: hiddenEmail
                             ? String(localized: "Apple no le pasa tu correo a Chirogra · sesión iniciada en este \(device)")
                             : String(localized: "Sesión iniciada con Apple en este \(device)"))
                            .font(.subheadline).foregroundStyle(Palette.ink2)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 8)
                    Button(String(localized: "Cerrar sesión en este \(device)")) { signOut() }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
            } footer: {
                Text("Los bancos dejan de actualizarse en este \(device) hasta que vuelvas a entrar. Tus libros se quedan como están.")
            }
            SettingsSection {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: planName).fontWeight(.semibold).foregroundStyle(Palette.ink)
                        if !planPrice.isEmpty {
                            Text(verbatim: planPrice).font(.subheadline).foregroundStyle(Palette.ink2)
                        }
                    }
                    Spacer(minLength: 8)
                    Button("Ver planes…") { showsPlans = true }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                }
            } header: {
                SectionLabel(text: String(localized: "Plan"))
            }
            SettingsSection {
                ForEach(banks) { connection in
                    macBankRow(connection)
                }
                Button("Gestionar bancos…") { openSidebarItem?(.banking(.connected)) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
            } header: {
                SectionLabel(text: banksHeader)
            }
            SettingsSection {
                HStack(spacing: 12) {
                    Text("Desconecta todos los bancos y borra tu cuenta de Chirogra. Tus libros no se tocan: siguen en tu iCloud.")
                        .foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Borrar la cuenta…", role: .destructive) { asksDelete = true }
                        .buttonStyle(.bordered).buttonBorderShape(.capsule)
                        .foregroundStyle(Palette.negative)
                        .disabled(working)
                }
            } header: {
                SectionLabel(text: String(localized: "Borrar la cuenta"))
            }
        }
        .screenBackground()
        .navigationTitle("Cuenta de Chirogra")
    }

    /// «Ribera Bank · 2 cuentas» con el estado a la derecha.
    private func macBankRow(_ connection: BankConnection) -> some View {
        let state = sync.liveState(of: connection)
        let count = feeds.filter { $0.connectionID == connection.id && $0.accountID != nil }.count
        return HStack(spacing: 10) {
            BankLogo(connection: connection, size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: connection.institutionName).foregroundStyle(Palette.ink)
                Text(verbatim: count == 1 ? String(localized: "1 cuenta") : String(localized: "\(count) cuentas"))
                    .font(.subheadline).foregroundStyle(Palette.ink2)
            }
            Spacer(minLength: 8)
            HStack(spacing: 5) {
                StatusDot(color: state.dot)
                Text(verbatim: state.word).foregroundStyle(state.textColor)
            }
            .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
    #endif

    private func signOut() {
        Task {
            await BankPush.forget()
            await account.signOut()
            dismiss()
        }
    }

    private var list: some View {
        List {
            Section {
                Text("Solo sirve para el banco conectado. Tus libros no viven aquí: están en tu iCloud.")
                    .font(.subheadline).foregroundStyle(Palette.ink2)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            }
            Section {
                HStack(spacing: 12) {
                    IconTile(systemImage: "apple.logo", foreground: Palette.ink, symbol: Palette.surface)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: hiddenEmail ? String(localized: "Correo oculto de Apple") : (account.session?.email ?? ""))
                            .foregroundStyle(Palette.ink)
                        Text(verbatim: hiddenEmail
                             ? String(localized: "Apple no le pasa tu correo a Chirogra · sesión iniciada en este \(device)")
                             : String(localized: "Sesión iniciada con Apple en este \(device)"))
                            .font(.footnote).foregroundStyle(Palette.ink2)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Section {
                Button { showsPlans = true } label: {
                    HStack {
                        Text(verbatim: planName).foregroundStyle(Palette.ink)
                        Spacer(minLength: 8)
                        Text(verbatim: planPrice).foregroundStyle(Palette.ink2)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.chevron)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } header: {
                SectionLabel(text: String(localized: "Plan"))
            }
            Section {
                ForEach(banks) { connection in
                    NavigationLink { BankDetailView.page(connection) } label: { bankRow(connection) }
                }
                NavigationLink { StablePage { ConnectedBanksView() }.equatable() } label: {
                    Text("Gestionar bancos").foregroundStyle(Palette.brand)
                }
            } header: {
                SectionLabel(text: banksHeader)
            }
            Section {
                Button(String(localized: "Cerrar sesión en este \(device)")) { signOut() }
                .foregroundStyle(Palette.brand)
                .frame(maxWidth: .infinity)
            } footer: {
                Text("Los bancos dejan de actualizarse en este \(device) hasta que vuelvas a entrar. Tus libros se quedan como están.")
            }
            Section {
                Button("Borrar la cuenta", role: .destructive) { asksDelete = true }
                    .frame(maxWidth: .infinity)
                    .disabled(working)
            } footer: {
                Text("Desconecta todos los bancos y borra tu cuenta de Chirogra. Tus libros no se tocan: siguen en tu iCloud.")
            }
        }
        .groupedList()
        .padReadingList(PadReading.detail)
        .screenBackground()
        .navigationTitle("Cuenta de Chirogra")
        .headerTitle()
    }

    private var planName: String {
        switch (subscription.status, subscription.plan) {
        case (.subscribed, .bank): "Chirogra + Bank"
        case (.subscribed, .accountant): String(localized: "Chirogra para contadores")
        case (.subscribed, .standard): "Chirogra"
        default: String(localized: "Sin plan")
        }
    }

    private var planPrice: String {
        let product: Product? = switch subscription.plan {
        case .standard: subscription.product
        case .bank: subscription.bankProduct
        case .accountant: subscription.accountantProduct
        }
        guard case .subscribed = subscription.status, let price = product?.displayPrice else { return "" }
        return String(localized: "\(price) al mes")
    }

    private func bankRow(_ connection: BankConnection) -> some View {
        let state = sync.liveState(of: connection)
        let count = feeds.filter { $0.connectionID == connection.id && $0.accountID != nil }.count
        return HStack(spacing: 12) {
            BankLogo(connection: connection, size: Metrics.iconTile)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: connection.institutionName).foregroundStyle(Palette.ink)
                HStack(spacing: 5) {
                    StatusDot(color: state.dot)
                    HStack(spacing: 0) {
                        Text(verbatim: state.word).foregroundStyle(state.textColor)
                        if case .upToDate = state {
                            Text(verbatim: " · " + (count == 1 ? String(localized: "1 cuenta") : String(localized: "\(count) cuentas")))
                                .foregroundStyle(Palette.ink2)
                        }
                    }
                }
                .font(.footnote)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Borra la cuenta en el servidor (que desconecta todos los bancos en Plaid) y deja los bancos de esta cuenta como
    /// desconectados en los libros; lo traído se queda. Antes, Apple pide confirmarlo (Face ID o contraseña) y da el
    /// código con el que el servidor revoca Iniciar sesión con Apple; si la persona cancela, no se borra nada. Las
    /// pruebas de la app Debug (`-qa.bancoPrueba`, sin Apple ID en el simulador) se lo saltan.
    private func deleteAccount() async {
        working = true
        defer { working = false }
        do {
            var appleCode: String?
            if BankServer.testSecret == nil {
                guard let code = try await AppleAuthorizationCode.request() else { return }
                appleCode = code
            }
            try await BankServer.deleteAccount(appleCode: appleCode)
            // El servidor los desconectó todos, de todas las empresas: en los libros de cada una, también.
            let books = Bookkeeper(context: modelContext)
            let all = (try? modelContext.fetch(FetchDescriptor<BankConnection>())) ?? []
            for connection in all where connection.status != .disconnected && sync.isMine(connection) {
                try? BankFeedSync.pinned(books, to: connection).disconnectBankConnection(connection)
            }
            account.forget()
            dismiss()
        } catch ChirograAccountError.apple {
            errorMessage = String(localized: "Apple no pudo confirmarlo. Inténtalo otra vez.")
        } catch {
            errorMessage = BankText.message(for: error)
        }
    }
}
