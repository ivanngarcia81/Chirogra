import ChirograCore
import Foundation
import SwiftData

public enum BookkeepingError: Error, Equatable, LocalizedError {
    case noCompany
    case companyAlreadyExists
    case missingSystemAccount(AccountSubtype)
    case unknownAccount
    case invalidEntry(JournalValidationError)
    case invalidDocument(PostingError)
    case invalidState(String)
    case overpayment(balanceDue: Int64)
    case exceedsCreditable(Int64)
    case wrongClosingPassword
    /// Sin contraseña de cierre, registrar en un periodo cerrado pide un motivo (QA Hudson, H02).
    case closedPeriodReasonRequired
    case duplicateAccountCode(String)
    /// La suscripción terminó: los libros se pueden ver y exportar, pero no se registra nada (`Bookkeeper.isReadOnly`).
    case readOnly
    /// Esquema 4: ya hay tantas empresas activas como permite el plan (`Bookkeeper.companyLimit`).
    case companyLimitReached(Int)
    /// Esquema 4: el asiento tiene líneas de una conciliación terminada; para cambiarlo hay que confirmarlo
    /// (`Bookkeeper.allowingReconciledChanges()`).
    case reconciledLines

    public var errorDescription: String? {
        switch self {
        case .noCompany: String(localized: "Todavía no hay una empresa configurada.")
        case .companyAlreadyExists: String(localized: "La empresa ya está configurada.")
        case .missingSystemAccount(let subtype): String(localized: "Falta la cuenta de sistema «\(subtype.rawValue)».")
        case .unknownAccount: String(localized: "La cuenta indicada no existe.")
        case .invalidEntry(let error): error.localizedMessage
        case .invalidDocument(let error): error.localizedMessage
        case .invalidState(let message): message
        case .overpayment(let balance): String(localized: "El importe supera el saldo pendiente (\(Money(minorUnits: balance).formatted())).")
        case .exceedsCreditable(let available):
            String(localized: "La nota supera lo que queda por acreditar de la factura (\(Money(minorUnits: available).formatted())).")
        case .wrongClosingPassword: String(localized: "La contraseña de cierre no es correcta.")
        case .closedPeriodReasonRequired: String(localized: "Escribe el motivo para registrar en un periodo cerrado.")
        case .duplicateAccountCode(let code): String(localized: "Ya hay una cuenta activa con el número \(code).")
        // Quien nunca se ha suscrito no ve «terminó» (3.er tester de Userbrain, 16-nov): se le invita a la prueba.
        case .readOnly: Bookkeeper.readOnlyCanStartTrial
            ? String(localized: "Para registrar, empieza tu prueba gratis de 14 días con «Probar gratis». Hoy no se te cobra nada.")
            : String(localized: "Tus libros están en solo lectura porque la suscripción terminó. Suscríbete para seguir registrando.")
        case .companyLimitReached(let limit):
            limit == 1 ? String(localized: "Tu plan incluye una empresa. Con el plan para contadores llevas todas las que quieras.")
                : String(localized: "Tu plan incluye hasta \(limit) empresas. Archiva una para añadir otra.")
        case .reconciledLines:
            String(localized: "Este movimiento ya está conciliado con el extracto del banco. Si lo cambias, la conciliación dejará de cuadrar.")
        }
    }
}

extension JournalValidationError {
    public var localizedMessage: String {
        switch self {
        case .tooFewLines: String(localized: "Un asiento necesita al menos dos líneas.")
        case .emptyLine(let index): String(localized: "La línea \(index + 1) no tiene importe.")
        case .negativeAmount(let index): String(localized: "La línea \(index + 1) tiene un importe negativo.")
        case .amountTooLarge(let index):
            String(localized: "El importe de la línea \(index + 1) pasa del máximo de \(Money(minorUnits: Money.maximumMinorUnits).formatted()).")
        case .bothSides(let index): String(localized: "La línea \(index + 1) tiene importe en el debe y en el haber.")
        case .singleAccount: String(localized: "El asiento necesita al menos dos cuentas distintas.")
        case .unbalanced(let debits, let credits):
            String(localized: "El debe (\(Money(minorUnits: debits).formatted())) y el haber (\(Money(minorUnits: credits).formatted())) no cuadran.")
        case .unknownAccount(let index): String(localized: "La cuenta de la línea \(index + 1) no existe.")
        case .accountNotPostable(let index): String(localized: "La cuenta de la línea \(index + 1) está archivada o es una cuenta padre.")
        case .periodLocked(let lockDate): String(localized: "El periodo está cerrado hasta el \(AuditFormat.day(lockDate)).")
        }
    }
}

extension PostingError {
    public var localizedMessage: String {
        switch self {
        case .noLines: String(localized: "El documento no tiene líneas.")
        case .nonPositiveAmount: String(localized: "Todos los importes deben ser mayores que cero.")
        case .sameAccount: String(localized: "La cuenta de origen y la de destino no pueden ser la misma.")
        case .invalidDiscount: String(localized: "El descuento no puede ser negativo ni mayor que el subtotal.")
        }
    }
}

/// Punto único de escritura contable: convierte documentos en asientos con `ChirograCore`,
/// los valida y los guarda en una sola operación (DISEÑO §6.3). Las vistas no escriben asientos por su cuenta.
@MainActor
public struct Bookkeeper {
    public let context: ModelContext
    public var actor: String
    /// Esquema 4: empresa con la que trabaja. `nil` = la activa del aparato (`ActiveCompany`) o, si no hay, la primera
    /// (`resolvedCompanyID()`, `Bookkeeper+Companies.swift`).
    public var companyID: UUID?
    /// `true` en la copia que devuelve `unlockedForClosedPeriod(password:)`: deja registrar en un periodo cerrado.
    public private(set) var allowsPostingInClosedPeriod = false
    /// `true` en la copia que devuelve `allowingReconciledChanges()`: deja revertir asientos con líneas conciliadas.
    public private(set) var allowsChangingReconciled = false
    /// En la copia que usa `inSaveBatches`: `commit` no guarda (guarda la tanda entera)…
    private(set) var savesDeferred = false
    /// …y lo ya leído de su empresa (`batchCache`).
    private var savedBatchCache: BatchCache?

    public init(context: ModelContext, actor: String = "", companyID: UUID? = nil) {
        self.context = context
        self.actor = actor
        self.companyID = companyID
    }

    /// Copia que deja cambiar (revertir, editar, anular) asientos con líneas de una conciliación terminada, después de
    /// que el usuario confirme el aviso (DISEÑO §4.6). Queda en la auditoría al revertir.
    public func allowingReconciledChanges() -> Bookkeeper {
        var copy = self
        copy.allowsChangingReconciled = true
        return copy
    }

    /// Copia de este `Bookkeeper` que puede registrar con fecha en un periodo cerrado. Si la empresa tiene
    /// contraseña de cierre hay que darla; si no tiene, hay que escribir el motivo (QA Hudson, H02: antes bastaba un
    /// toque). El motivo, si lo hay, queda en la auditoría junto con la autorización (DISEÑO §6.6).
    public func unlockedForClosedPeriod(password: String?, reason: String = "") throws -> Bookkeeper {
        let company = try company()
        let reason = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        if let company, company.hasClosingPassword {
            guard let password, ClosingPassword.verify(password, against: company.closingPasswordHash) else {
                throw BookkeepingError.wrongClosingPassword
            }
        } else if reason.isEmpty {
            throw BookkeepingError.closedPeriodReasonRequired
        }
        var unlocked = self
        unlocked.allowsPostingInClosedPeriod = true
        // El motivo va también solo, en el detalle del evento, para la lista «Cambios después del cierre».
        insert(AuditEvent(actor: actor, entityName: "Company", entityID: company?.id, action: "unlockClosedPeriod",
                          summary: reason.isEmpty
                              ? String(localized: "Registro en periodo cerrado autorizado")
                              : String(localized: "Registro en periodo cerrado autorizado. Motivo: \(reason)"),
                          device: Self.deviceName, changeDetails: reason))
        return unlocked
    }

    // MARK: - Consultas

    /// La empresa de este `Bookkeeper` (`resolvedCompanyID()`).
    public func company() throws -> Company? {
        guard let id = try resolvedCompanyID() else { return nil }
        var descriptor = FetchDescriptor<Company>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    public func accounts(includeArchived: Bool = false) throws -> [Account] {
        let all = try fetch(Account.self, sortBy: [SortDescriptor(\.code), SortDescriptor(\.name)])
        return includeArchived ? all : all.filter { !$0.isArchived }
    }

    public func account(id: UUID?) throws -> Account? {
        guard let id else { return nil }
        let cache = batchCache
        if let cached = cache?.accounts[id] { return cached }
        let found = try fetch(Account.self, #Predicate { $0.id == id }, limit: 1).first
        if let found { cache?.accounts[id] = found }
        return found
    }

    /// Primera cuenta activa de sistema (o, si no hay, cualquiera) con ese subtipo.
    public func systemAccount(_ subtype: AccountSubtype) throws -> Account {
        let raw = subtype.rawValue
        let candidates = try fetch(Account.self, #Predicate { $0.subtypeRaw == raw && !$0.isArchived },
                                   sortBy: [SortDescriptor(\.code)])
        guard let account = candidates.first(where: \.isSystem) ?? candidates.first else {
            throw BookkeepingError.missingSystemAccount(subtype)
        }
        return account
    }

    public func entry(id: UUID?) throws -> JournalEntry? {
        guard let id else { return nil }
        return try fetch(JournalEntry.self, #Predicate { $0.id == id }, limit: 1).first
    }

    /// Asientos contabilizados de la empresa.
    public func postedEntries() throws -> [JournalEntry] {
        try postedEntries(withLines: false)
    }

    /// `withLines`: trae también sus líneas en la misma lectura (`relationshipKeyPathsForPrefetching`), para quien las
    /// recorre todas. Sin eso, cada `entry.lines` era una consulta aparte a SQLite: con 5.000 asientos, leer el diario
    /// tardaba 0,85 s en Debug, y 0,39 s así (revisión externa (3), punto 6: la campana de Inicio).
    func postedEntries(withLines: Bool) throws -> [JournalEntry] {
        DiaryReads.current?.count += 1
        let posted = EntryStatus.posted.rawValue
        var descriptor = FetchDescriptor<JournalEntry>(predicate: try scoped(#Predicate { $0.statusRaw == posted }))
        if withLines { descriptor.relationshipKeyPathsForPrefetching = [\.lines] }
        return try context.fetch(descriptor)
    }

    /// Líneas contabilizadas en el formato de los reportes de `ChirograCore` (con el asiento, para el flujo de efectivo).
    /// Con los importes recortados al tope (`JournalLine.ledgerDebit`).
    public func ledgerLines() throws -> [LedgerLine] {
        try postedEntries(withLines: true).flatMap { entry in
            (entry.lines ?? []).compactMap { line in
                guard let accountID = line.account?.id else { return nil }
                return LedgerLine(accountID: accountID, date: entry.date, debit: line.ledgerDebit, credit: line.ledgerCredit, entryID: entry.id)
            }
        }
    }

    /// Las líneas contabilizadas de **una** cuenta (por su relación, sin recorrer todo el diario): para saldos sueltos,
    /// como el sales tax de cada empresa en la lista de empresas o el aviso de sales tax, que con muchas empresas
    /// (plan para contadores sin límite) no pueden leer todos los asientos de cada una.
    public func postedLedgerLines(of account: Account) -> [LedgerLine] {
        (account.lines ?? []).compactMap { line in
            guard let entry = line.entry, entry.status == .posted else { return nil }
            return LedgerLine(accountID: account.id, date: entry.date, debit: line.ledgerDebit, credit: line.ledgerCredit, entryID: entry.id)
        }
    }

    /// Saldo contabilizado de una cuenta (sus propias líneas), hasta `asOf` si se da.
    public func postedBalance(of account: Account, asOf: Date? = nil) -> Int64 {
        ReportBuilder.balance(of: account.ledgerAccount, lines: postedLedgerLines(of: account), asOf: asOf)
    }

    public func ledgerAccounts() throws -> [LedgerAccount] {
        try accounts(includeArchived: true).map(\.ledgerAccount)
    }

    public func fiscalYearStart(containing date: Date, calendar: Calendar = .current) throws -> Date {
        let month = try company()?.fiscalYearStartMonth ?? 1
        let components = calendar.dateComponents([.year, .month], from: date)
        let year = (components.month ?? 1) >= month ? (components.year ?? 2026) : (components.year ?? 2026) - 1
        return calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? date
    }

    // MARK: - Alta de empresa

    /// Crea la empresa, el plan de cuentas de la plantilla de su sector y las series de numeración, y la deja activa
    /// en este aparato. Esquema 4: con un `Bookkeeper` de `forNewCompany()` da de alta **otra** empresa (con el id de
    /// ese `Bookkeeper`), dentro del límite del plan; con uno sin `companyID`, solo la primera (si ya hay una, falla
    /// con `companyAlreadyExists`, como antes).
    @discardableResult
    public func setUpCompany(
        legalName: String,
        displayName: String = "",
        entityType: EntityType = .soleProprietorship,
        state: String = "",
        sector: BusinessSector = .services,
        locale: Locale = .current
    ) throws -> Company {
        guard try company() == nil else { throw BookkeepingError.companyAlreadyExists }
        let existing = try companies(includeArchived: true)
        if !existing.isEmpty, try !canAddCompany() { throw BookkeepingError.companyLimitReached(Self.companyLimit) }
        let company = Company(legalName: legalName, displayName: displayName, entityType: entityType, state: state)
        if let companyID { company.id = companyID }
        company.sectorRaw = sector.rawValue
        company.sortOrder = (existing.map(\.sortOrder).max() ?? -1) + 1
        context.insert(company)
        let books = forCompany(company.id)
        for entry in sector.template.entries {
            books.insert(Account(code: entry.code, name: entry.name(for: locale), subtype: entry.subtype, isSystem: entry.isSystem))
        }
        for kind in DocumentKind.allCases {
            let format = kind.defaultFormat
            books.insert(NumberSequence(kind: kind, prefix: format.prefix, nextNumber: format.firstNumber, minimumDigits: format.minimumDigits))
        }
        books.audit("Company", company.id, "create", String(localized: "Alta de \(legalName)"))
        try context.save()
        ActiveCompany.select(company)
        return company
    }

    // MARK: - Asientos

    public func validator() throws -> JournalValidator {
        let infos = Dictionary(uniqueKeysWithValues: try accounts(includeArchived: true).map { ($0.id, $0.accountInfo) })
        let lockDate = allowsPostingInClosedPeriod ? nil : try company()?.lockDate
        return JournalValidator(lockDate: lockDate, accountLookup: { infos[$0] })
    }

    public func validate(_ draft: JournalEntryDraft) throws {
        try validate(draft, allowingAmountsAboveLimit: false)
    }

    /// `allowingAmountsAboveLimit`: solo para la reversión de un asiento que ya está en los libros (ver
    /// `JournalValidator.allowsAmountsAboveLimit`).
    func validate(_ draft: JournalEntryDraft, allowingAmountsAboveLimit: Bool) throws {
        try validate(draft, accounts: try accounts(of: draft), allowingAmountsAboveLimit: allowingAmountsAboveLimit)
    }

    /// Con las cuentas del asiento ya leídas (`accounts(of:)`): una que no está es de otra empresa o no existe.
    private func validate(_ draft: JournalEntryDraft, accounts: [UUID: Account], allowingAmountsAboveLimit: Bool) throws {
        do {
            let infos = accounts.mapValues(\.accountInfo)
            let lockDate = allowsPostingInClosedPeriod ? nil : try company()?.lockDate
            var checker = JournalValidator(lockDate: lockDate, accountLookup: { infos[$0] })
            checker.allowsAmountsAboveLimit = allowingAmountsAboveLimit
            try checker.validate(draft)
        } catch let error as JournalValidationError {
            throw BookkeepingError.invalidEntry(error)
        }
    }

    /// Las cuentas de las líneas del asiento (de esta empresa, también archivadas), en una búsqueda: leer el plan entero
    /// dos veces era lo que más costaba de cada asiento al registrar muchos movimientos del banco seguidos.
    private func accounts(of draft: JournalEntryDraft) throws -> [UUID: Account] {
        let ids = Array(Set(draft.lines.map(\.accountID)))
        let found = batchCache == nil ? try fetch(Account.self, #Predicate { ids.contains($0.id) })
                                      : try ids.compactMap { try account(id: $0) }
        return Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Valida y guarda un asiento. Se valida antes de insertar nada, así que si falla no queda nada escrito.
    @discardableResult
    public func post(_ draft: JournalEntryDraft, sourceDocumentID: UUID? = nil, save: Bool = true) throws -> JournalEntry {
        try post(draft, sourceDocumentID: sourceDocumentID, save: save, allowingAmountsAboveLimit: false)
    }

    func post(_ draft: JournalEntryDraft, sourceDocumentID: UUID?, save: Bool, allowingAmountsAboveLimit: Bool) throws -> JournalEntry {
        let accountsByID = try accounts(of: draft)
        try validate(draft, accounts: accountsByID, allowingAmountsAboveLimit: allowingAmountsAboveLimit)

        let entry = JournalEntry(number: try nextNumber(.journalEntry), date: draft.date, memo: draft.memo, source: draft.source)
        entry.sourceDocumentID = sourceDocumentID
        insert(entry)
        for (index, line) in draft.lines.enumerated() {
            guard let account = accountsByID[line.accountID] else { throw BookkeepingError.unknownAccount }
            let model = JournalLine(account: account, debit: line.debit, credit: line.credit, memo: line.memo, order: index)
            model.entry = entry
            insert(model)
        }
        audit("JournalEntry", entry.id, "post", draft.source == .accountantAdjustment
              ? String(localized: "Ajuste del contador \(entry.number): \(draft.memo)")
              : String(localized: "Asiento \(entry.number): \(draft.memo)"))
        if save { try saveOrRollback() }
        return entry
    }

    /// Revierte un asiento contabilizado con un asiento espejo (los asientos nunca se editan ni se borran).
    @discardableResult
    public func reverse(_ entry: JournalEntry, on date: Date = Date(), memo: String? = nil, save: Bool = true) throws -> JournalEntry {
        try reverse(entry, on: date, memo: memo, save: save, keepingReconciliation: false)
    }

    /// `keepingReconciliation`: quien llama pasa la conciliación al asiento nuevo (`carryReconciliation`), así que no
    /// hace falta confirmarlo ni anotar «Asiento conciliado cambiado».
    func reverse(_ entry: JournalEntry, on date: Date = Date(), memo: String? = nil, save: Bool = true,
                 keepingReconciliation: Bool) throws -> JournalEntry {
        guard entry.status == .posted, !entry.isReversed, entry.reversesEntryID == nil else {
            throw BookkeepingError.invalidState(String(localized: "Este asiento ya fue revertido o es una reversión."))
        }
        if !keepingReconciliation, try hasReconciledLines(entry) {
            guard allowsChangingReconciled else { throw BookkeepingError.reconciledLines }
            audit("JournalEntry", entry.id, "changeReconciled", String(localized: "Asiento conciliado cambiado: \(entry.number)"))
        }
        var draft = entry.draft.reversal(on: date, memo: memo)
        // La reversión de un ajuste del contador también es suya: sale con la marca y en el filtro «Del contador»
        // (decisión del usuario del 11-nov). Sigue enlazada con `reversesEntryID`, así que cuenta como reversión.
        if entry.source == .accountantAdjustment { draft.source = .accountantAdjustment }
        // Un asiento que ya pasaba del tope (de la 1.4, de iCloud o de una copia vieja) se puede revertir o anular: es la
        // forma de quitarlo de los libros. La reversión es su espejo, así que no mete importes nuevos (revisión del 9-dic).
        let reversal = try post(draft, sourceDocumentID: entry.sourceDocumentID, save: false, allowingAmountsAboveLimit: true)
        reversal.reversesEntryID = entry.id
        entry.reversedByEntryID = reversal.id
        if save { try saveOrRollback() }
        return reversal
    }

    // MARK: - Ventas

    /// Guarda un borrador de factura. Si `existing` ya existe, reescribe **todos** sus campos y
    /// reemplaza sus líneas, para que un reintento de emisión use siempre los datos actuales del editor.
    @discardableResult
    public func saveDraft(_ input: InvoiceDraftInput, into existing: Invoice? = nil) throws -> Invoice {
        if let existing, existing.status != .draft {
            throw BookkeepingError.invalidState(String(localized: "Solo se pueden editar facturas en borrador."))
        }
        let invoice = existing ?? Invoice(customer: input.customer, issueDate: input.issueDate, dueDate: input.dueDate)
        if existing == nil {
            insert(invoice)
            invoice.pricesIncludeTax = try company()?.pricesIncludeTax ?? false
        }
        apply(input, to: invoice)
        try storeDraftTotals(of: invoice)
        try saveOrRollback()
        return invoice
    }

    /// Copia en la factura los datos del editor y reemplaza sus líneas (borrador o, al editar, factura emitida).
    func apply(_ input: InvoiceDraftInput, to invoice: Invoice) {
        if let pricesIncludeTax = input.pricesIncludeTax { invoice.pricesIncludeTax = pricesIncludeTax }
        invoice.customer = input.customer
        invoice.issueDate = input.issueDate
        invoice.dueDate = input.dueDate
        invoice.taxGroupID = input.taxGroupID
        invoice.discount = input.discount
        invoice.customerMessage = input.customerMessage
        for line in invoice.lines ?? [] { context.delete(line) }
        invoice.lines = []
        for (index, line) in input.lines.enumerated() {
            let model = InvoiceLine(details: line.details, quantity: line.quantity, unitPrice: line.unitPrice,
                                    isTaxable: line.isTaxable, incomeAccountID: line.incomeAccountID, order: index)
            model.invoice = invoice
            insert(model)
        }
    }

    /// Guarda en el borrador los totales con las reglas de emisión (impuesto, descuento, impuesto incluido), para que
    /// las listas muestren lo mismo que el detalle sin calcularlos por fila. Devuelve si cambió algo.
    @discardableResult
    func storeDraftTotals(of invoice: Invoice) throws -> Bool {
        guard invoice.status == .draft else { return false }
        let totals = try totals(for: invoice)
        guard invoice.subtotal != totals.subtotal || invoice.taxTotal != totals.tax || invoice.total != totals.total else { return false }
        invoice.subtotal = totals.subtotal
        invoice.taxTotal = totals.tax
        invoice.total = totals.total
        return true
    }

    /// Recalcula los totales guardados de los borradores (los de antes de guardarse así, o si cambió una tasa o la
    /// exención del cliente). Solo guarda si alguno cambió. Devuelve cuántos cambiaron.
    @discardableResult
    public func refreshDraftTotals() throws -> Int {
        let draft = InvoiceStatus.draft.rawValue
        let drafts = try fetch(Invoice.self, #Predicate { $0.statusRaw == draft })
        var changed = 0
        for invoice in drafts where try storeDraftTotals(of: invoice) { changed += 1 }
        if changed > 0 { try saveOrRollback() }
        return changed
    }

    /// Componentes de impuesto de un grupo, con la cuenta de pasivo de cada agencia. El id también puede ser
    /// el de una sola `TaxRate` (esquema 2: «tasa predeterminada»), que cuenta como grupo de un componente.
    public func taxComponents(groupID: UUID?, on date: Date) throws -> [TaxComponent] {
        guard let groupID else { return [] }
        let rates: [TaxRate]
        if let group = try taxGroup(id: groupID) {
            rates = group.sortedRates
        } else if let rate = try taxRate(id: groupID) {
            rates = [rate]
        } else {
            return []
        }
        let fallback = try systemAccount(.salesTaxPayable).id
        return rates.filter { $0.isEffective(on: date) }.map { rate in
            TaxComponent(id: rate.id, name: rate.name, rateMillionths: rate.rateMillionths,
                         liabilityAccountID: rate.agency?.liabilityAccountID ?? fallback)
        }
    }

    public func taxRate(id: UUID?) throws -> TaxRate? {
        guard let id else { return nil }
        return try fetch(TaxRate.self, #Predicate { $0.id == id }, limit: 1).first
    }

    public func taxGroup(id: UUID?) throws -> TaxGroup? {
        guard let id else { return nil }
        return try fetch(TaxGroup.self, #Predicate { $0.id == id }, limit: 1).first
    }

    /// Componentes con que se **emitió** una factura (tasas guardadas en `taxLines`), para que las notas de crédito
    /// y los reportes no cambien si después se edita una tasa. La cuenta de pasivo es la actual de cada agencia.
    public func issuedTaxComponents(of invoice: Invoice) throws -> [TaxComponent] {
        let fallback = try systemAccount(.salesTaxPayable).id
        return try (invoice.taxLines ?? []).sorted { $0.name < $1.name }.map { line in
            TaxComponent(id: line.taxRateID ?? line.id, name: line.name, rateMillionths: line.rateMillionths,
                         liabilityAccountID: try taxRate(id: line.taxRateID)?.agency?.liabilityAccountID ?? fallback)
        }
    }

    /// Emite una factura en borrador: calcula impuestos, asigna número y contabiliza
    /// Debe CxC / Haber Ingresos + Sales Tax Payable.
    @discardableResult
    public func issue(_ invoice: Invoice) throws -> JournalEntry {
        guard invoice.status == .draft else { throw BookkeepingError.invalidState(String(localized: "La factura ya fue emitida.")) }
        // Nada se modifica hasta que el asiento es válido: el número se reserva después.
        let number = invoice.number.isEmpty ? try peekDocumentNumber(.invoice) : invoice.number
        let components = try taxComponents(groupID: invoice.taxGroupID, on: invoice.issueDate)
        let posting = try invoicePosting(for: invoice, number: number, taxComponents: components)

        try validate(posting.entry)
        if invoice.number.isEmpty { invoice.number = try nextDocumentNumber(.invoice) }
        let entry = try post(posting.entry, sourceDocumentID: invoice.id, save: false)
        entry.lines?.forEach { $0.customerID = invoice.customer?.id }
        invoice.journalEntryID = entry.id
        store(posting, in: invoice)
        invoice.status = .sent
        try saveOrRollback()
        return entry
    }

    /// Asiento de emisión de la factura con sus datos actuales: Debe CxC / Haber Ingresos (+ Sales Tax Payable, − descuento).
    func invoicePosting(for invoice: Invoice, number: String, taxComponents components: [TaxComponent]) throws -> InvoicePosting {
        try invoicePosting(number: number, customer: invoice.customer, date: invoice.issueDate,
                           lines: invoice.sortedLines.map { ($0.incomeAccountID, $0.amount, $0.isTaxable, $0.details) },
                           discount: invoice.discount, pricesIncludeTax: invoice.pricesIncludeTax, taxComponents: components)
    }

    /// El mismo asiento a partir de los datos sueltos (p. ej. los del editor, antes de tocar la factura).
    func invoicePosting(number: String, customer: Customer?, date: Date, lines raw: [(UUID?, Int64, Bool, String)],
                        discount: Int64, pricesIncludeTax: Bool, taxComponents components: [TaxComponent]) throws -> InvoicePosting {
        let receivable = try systemAccount(.accountsReceivable)
        let defaultIncome = try systemAccount(.sales).id
        let lines = raw.map { SalesLine(incomeAccountID: $0.0 ?? defaultIncome, amount: $0.1, isTaxable: $0.2, memo: $0.3) }
        let discountAccountID = discount > 0 ? try systemAccount(.salesDiscount).id : nil
        do {
            return try PostingRules.invoice(
                date: date,
                memo: String(localized: "Factura \(number) · \(customer?.name ?? "")"),
                receivableAccountID: receivable.id,
                lines: lines,
                taxComponents: components,
                customerIsTaxExempt: customer?.isTaxExempt ?? false,
                discount: discount,
                discountAccountID: discountAccountID,
                pricesIncludeTax: pricesIncludeTax
            )
        } catch {
            throw BookkeepingError.invalidDocument(error)
        }
    }

    /// Guarda en la factura los totales y el desglose de impuesto (`InvoiceTaxLine`) de su asiento de emisión.
    func store(_ posting: InvoicePosting, in invoice: Invoice) {
        invoice.subtotal = posting.subtotal
        invoice.taxTotal = posting.totalTax
        invoice.total = posting.total
        for line in invoice.taxLines ?? [] { context.delete(line) }
        invoice.taxLines = posting.taxes.map {
            InvoiceTaxLine(taxRateID: $0.component.id, name: $0.component.name, rateMillionths: $0.component.rateMillionths,
                           taxableBase: $0.taxableBase, amount: $0.amount)
        }
    }

    /// Registra un cobro aplicado a una factura: Debe Banco / Haber CxC.
    @discardableResult
    public func recordPayment(
        for invoice: Invoice, amount: Int64, date: Date = Date(), depositAccount: Account, method: PaymentMethod = .bankTransfer,
        save: Bool = true
    ) throws -> PaymentReceived {
        guard invoice.isOpen else { throw BookkeepingError.invalidState(String(localized: "La factura no está pendiente de cobro.")) }
        guard amount <= invoice.balanceDue else { throw BookkeepingError.overpayment(balanceDue: invoice.balanceDue) }
        let receivable = try systemAccount(.accountsReceivable)

        let draft: JournalEntryDraft
        do {
            draft = try PostingRules.paymentReceived(
                date: date, memo: String(localized: "Cobro \(invoice.number) · \(invoice.customer?.name ?? "")"),
                amount: amount, depositAccountID: depositAccount.id, receivableAccountID: receivable.id
            )
        } catch {
            throw BookkeepingError.invalidDocument(error)
        }

        let payment = PaymentReceived(customer: invoice.customer, date: date, amount: amount, method: method, depositAccountID: depositAccount.id)
        let entry = try post(draft, sourceDocumentID: payment.id, save: false)
        insert(payment)
        entry.lines?.forEach { $0.customerID = invoice.customer?.id }
        payment.journalEntryID = entry.id
        let application = PaymentApplication(amount: amount, invoice: invoice)
        application.payment = payment
        insert(application)

        invoice.amountPaid += amount
        invoice.status = invoice.balanceDue == 0 ? .paid : .partiallyPaid
        if save { try saveOrRollback() }
        return payment
    }

    /// Un cobro está anulado cuando su asiento está revertido (`voidPayment`). No hay campo propio en el modelo: así no
    /// cambia el esquema de CloudKit.
    public func isVoided(_ payment: PaymentReceived) -> Bool {
        guard let entry = try? entry(id: payment.journalEntryID) else { return false }
        return entry.isReversed
    }

    /// Fecha del asiento que anuló el cobro (su fecha original, o el primer día abierto si su periodo estaba cerrado);
    /// `nil` si no está anulado.
    public func voidDate(of payment: PaymentReceived) -> Date? {
        guard let original = try? entry(id: payment.journalEntryID), let reversalID = original.reversedByEntryID else { return nil }
        return (try? entry(id: reversalID))?.date ?? original.date
    }

    /// Anula un cobro registrado por error (Eric, Beta Family, build 55: «un toque de más deja un cobro que no se puede
    /// borrar»): revierte su asiento —en su misma fecha, o en `date` si su periodo está cerrado y se elige el primer
    /// día abierto—, devuelve el importe al saldo de cada factura y, si el cobro salió de un movimiento del banco, ese
    /// movimiento vuelve a «Por revisar». El cobro y su aplicación se quedan (historial del cliente y de la factura,
    /// y la base de caja revierte también lo que reconoció).
    public func voidPayment(_ payment: PaymentReceived, on date: Date? = nil) throws {
        guard let original = try entry(id: payment.journalEntryID), original.status == .posted,
              !original.isReversed, original.reversesEntryID == nil else {
            throw BookkeepingError.invalidState(String(localized: "Este cobro ya está anulado."))
        }
        let applications = payment.applications ?? []
        do {
            try reverse(original, on: date ?? original.date,
                        memo: String(localized: "Anulación: \(original.memo)"), save: false)
            for application in applications {
                guard let invoice = application.invoice, invoice.status != .void else { continue }
                invoice.amountPaid = max(0, invoice.amountPaid - application.amount)
                invoice.status = invoice.balanceDue == 0 ? .paid
                    : (invoice.amountPaid > 0 || invoice.creditsApplied > 0 ? .partiallyPaid : .sent)
            }
            let paymentID: UUID? = payment.id
            let entryID: UUID? = original.id
            let linked = try fetch(BankTransaction.self, #Predicate { $0.createdDocumentID == paymentID || $0.matchedEntryID == entryID })
            for transaction in linked {
                transaction.status = .toReview
                transaction.matchedEntryID = nil
                transaction.matchedLineID = nil
                transaction.createdDocumentID = nil
                transaction.reviewedAt = nil
            }
            // En la bitácora va con la factura (no hay «Cobro» entre sus tipos): «Cobro anulado: INV-0003 · Cliente».
            for application in applications {
                guard let invoice = application.invoice else { continue }
                var changes = AuditChanges()
                changes.value(String(localized: "Fecha"), AuditChanges.day(payment.date))
                changes.value(String(localized: "Importe"), money: application.amount)
                audit("Invoice", invoice.id, "voidPayment",
                      String(localized: "Cobro anulado: \(invoice.number) · \(payment.customer?.name ?? "")"), changes: changes)
            }
            try commit()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Emite una nota de crédito contra una factura emitida: Debe Ingresos (+ Sales Tax Payable) / Haber CxC.
    /// El impuesto se calcula con las tasas con que se emitió la factura (`issuedTaxComponents`), aunque
    /// después se hayan editado. `amount` es siempre sin impuesto, también en facturas con precios con impuesto incluido.
    ///
    /// Se aplica primero al saldo pendiente de la factura; lo que sobra (p. ej. una devolución sobre una factura
    /// ya pagada) queda como **saldo a favor** del cliente: un saldo acreedor en CxC que luego se aplica a otra
    /// factura (`applyCustomerCredit`) o se reembolsa (`refundCustomerCredit`).
    @discardableResult
    public func issueCreditNote(
        for invoice: Invoice, amount: Int64, isTaxable: Bool, reason: String, date: Date = Date(), lineID: UUID? = nil
    ) throws -> CreditNote {
        guard [.sent, .partiallyPaid, .paid].contains(invoice.status) else {
            throw BookkeepingError.invalidState(String(localized: "Solo se acreditan facturas emitidas."))
        }
        let receivable = try systemAccount(.accountsReceivable)
        let lines = try creditLines(for: invoice, amount: amount, isTaxable: isTaxable, lineID: lineID)
        let components = try issuedTaxComponents(of: invoice)
        let number = try peekDocumentNumber(.creditNote)
        let posting: InvoicePosting
        do {
            posting = try PostingRules.creditNote(
                date: date, memo: String(localized: "Nota de crédito \(number) · \(invoice.number) · \(invoice.customer?.name ?? "")"),
                receivableAccountID: receivable.id,
                lines: lines, taxComponents: components, customerIsTaxExempt: invoice.customer?.isTaxExempt ?? false
            )
        } catch {
            throw BookkeepingError.invalidDocument(error)
        }
        let creditable = invoice.total - (invoice.creditNotes ?? []).reduce(0) { $0 + $1.total }
        guard posting.total <= creditable else { throw BookkeepingError.exceedsCreditable(creditable) }
        try validate(posting.entry)

        let note = CreditNote(invoice: invoice, date: date, amount: amount, isTaxable: isTaxable, reason: reason)
        note.number = try nextDocumentNumber(.creditNote)
        let accounts = Set(lines.map(\.incomeAccountID))
        note.incomeAccountID = accounts.count == 1 ? accounts.first : nil
        note.taxTotal = posting.totalTax
        note.total = posting.total
        note.unappliedAmount = posting.total
        let entry = try post(posting.entry, sourceDocumentID: note.id, save: false)
        entry.lines?.forEach { $0.customerID = invoice.customer?.id }
        note.journalEntryID = entry.id
        insert(note)
        if invoice.isOpen { apply(note, to: invoice, amount: min(posting.total, invoice.balanceDue), date: date) }
        try saveOrRollback()
        return note
    }

    /// Líneas de ingreso que rebaja una nota de crédito: las de la línea elegida de la factura o, sin línea,
    /// el importe repartido entre todas en proporción, cada parte en la cuenta de ingresos de su línea original.
    /// Sin impuesto (`isTaxable == false`) ninguna parte es gravable; con impuesto, cada parte conserva el de su línea.
    public func creditLines(for invoice: Invoice, amount: Int64, isTaxable: Bool, lineID: UUID? = nil) throws -> [SalesLine] {
        let fallback = try systemAccount(.sales).id
        let source = invoice.sortedLines.filter { lineID == nil || $0.id == lineID }.map {
            SalesLine(incomeAccountID: $0.incomeAccountID ?? fallback, amount: $0.amount, isTaxable: isTaxable && $0.isTaxable)
        }
        guard !source.isEmpty else {
            return amount > 0 ? [SalesLine(incomeAccountID: fallback, amount: amount, isTaxable: isTaxable)] : []
        }
        return PostingRules.prorated(amount, across: source)
    }

    /// Aplica saldo a favor del cliente a una de sus facturas pendientes, consumiendo sus notas de crédito
    /// de la más antigua a la más reciente. No genera asiento.
    public func applyCustomerCredit(to invoice: Invoice, amount: Int64, date: Date = Date()) throws {
        guard let customer = invoice.customer, invoice.isOpen else {
            throw BookkeepingError.invalidState(String(localized: "Solo se aplica saldo a favor a facturas pendientes de un cliente."))
        }
        guard amount > 0, amount <= customer.creditBalance, amount <= invoice.balanceDue else {
            throw BookkeepingError.overpayment(balanceDue: min(customer.creditBalance, invoice.balanceDue))
        }
        var remaining = amount
        for note in openCredits(of: customer) where remaining > 0 {
            let portion = min(note.unappliedAmount, remaining)
            apply(note, to: invoice, amount: portion, date: date)
            remaining -= portion
        }
        audit("Invoice", invoice.id, "applyCredit", String(localized: "Saldo a favor aplicado a \(invoice.number): \(Money(minorUnits: amount).formatted())"))
        try saveOrRollback()
    }

    /// Reembolsa saldo a favor al cliente: Debe CxC / Haber Banco.
    @discardableResult
    public func refundCustomerCredit(
        _ customer: Customer, amount: Int64, date: Date = Date(), from paymentAccount: Account
    ) throws -> JournalEntry {
        guard amount > 0, amount <= customer.creditBalance else { throw BookkeepingError.overpayment(balanceDue: customer.creditBalance) }
        let receivable = try systemAccount(.accountsReceivable)
        let draft: JournalEntryDraft
        do {
            draft = try PostingRules.customerRefund(date: date, memo: String(localized: "Reembolso a \(customer.name)"), amount: amount,
                                                    receivableAccountID: receivable.id, paymentAccountID: paymentAccount.id)
        } catch {
            throw BookkeepingError.invalidDocument(error)
        }
        let entry = try post(draft, sourceDocumentID: customer.id, save: false)
        entry.lines?.forEach { $0.customerID = customer.id }
        var remaining = amount
        for note in openCredits(of: customer) where remaining > 0 {
            let portion = min(note.unappliedAmount, remaining)
            note.unappliedAmount -= portion
            note.refundedAmount += portion
            remaining -= portion
        }
        try saveOrRollback()
        return entry
    }

    private func openCredits(of customer: Customer) -> [CreditNote] {
        (customer.creditNotes ?? []).filter { $0.unappliedAmount > 0 }.sorted { $0.date < $1.date }
    }

    private func apply(_ note: CreditNote, to invoice: Invoice, amount: Int64, date: Date) {
        guard amount > 0 else { return }
        insert(CreditApplication(note: note, invoice: invoice, amount: amount, date: date))
        note.unappliedAmount -= amount
        invoice.creditsApplied += amount
        invoice.status = invoice.balanceDue == 0 ? .paid : .partiallyPaid
    }

    /// Anula una factura sin cobros ni notas de crédito revirtiendo su asiento.
    public func void(_ invoice: Invoice, on date: Date = Date()) throws {
        // Tampoco con notas aunque no estén aplicadas (p. ej. una nota sobre la factura pagada y el cobro anulado después):
        // el saldo a favor seguiría vivo con la factura anulada (revisión del 23-nov).
        guard invoice.status == .sent, invoice.amountPaid == 0, invoice.creditsApplied == 0, (invoice.creditNotes ?? []).isEmpty else {
            throw BookkeepingError.invalidState(String(localized: "Solo se anulan facturas emitidas sin cobros ni notas de crédito."))
        }
        if let entry = try entry(id: invoice.journalEntryID) {
            try reverse(entry, on: date, memo: String(localized: "Anulación factura \(invoice.number)"), save: false)
        }
        invoice.status = .void
        audit("Invoice", invoice.id, "void", String(localized: "Factura \(invoice.number) anulada"),
              changes: { var c = AuditChanges(); c.value(String(localized: "Total"), money: invoice.total); return c }())
        try saveOrRollback()
    }

    // MARK: - Compras y gastos

    /// Registra una factura de proveedor: Debe Gastos / Haber CxP.
    @discardableResult
    public func record(_ bill: Bill, save: Bool = true) throws -> JournalEntry {
        guard bill.journalEntryID == nil else { throw BookkeepingError.invalidState(String(localized: "La factura del proveedor ya está registrada.")) }
        let payable = try account(id: bill.payableAccountID) ?? systemAccount(.accountsPayable)
        let lines = try costLines(bill.sortedLines.map { ($0.accountID, $0.amount, $0.details) })
        let reference = bill.vendorNumber.isEmpty ? bill.memo : bill.vendorNumber
        let draft: JournalEntryDraft
        do {
            draft = try PostingRules.bill(date: bill.billDate, memo: String(localized: "Factura \(reference) · \(bill.vendor?.name ?? "")"),
                                          payableAccountID: payable.id, lines: lines)
        } catch {
            throw BookkeepingError.invalidDocument(error)
        }
        let entry = try post(draft, sourceDocumentID: bill.id, save: false)
        entry.lines?.forEach { $0.vendorID = bill.vendor?.id }
        bill.payableAccountID = payable.id
        bill.journalEntryID = entry.id
        bill.total = draft.totalCredits
        bill.status = .open
        if save { try saveOrRollback() }
        return entry
    }

    /// Paga (total o parcialmente) una factura de proveedor: Debe CxP / Haber Banco.
    @discardableResult
    public func pay(
        _ bill: Bill, amount: Int64, date: Date = Date(), from paymentAccount: Account, method: PaymentMethod = .bankTransfer,
        reference: String = "", save: Bool = true
    ) throws -> BillPayment {
        guard bill.isOpen, bill.journalEntryID != nil else { throw BookkeepingError.invalidState(String(localized: "La factura del proveedor no está pendiente.")) }
        guard amount <= bill.balanceDue else { throw BookkeepingError.overpayment(balanceDue: bill.balanceDue) }
        let payable = try account(id: bill.payableAccountID) ?? systemAccount(.accountsPayable)
        let draft: JournalEntryDraft
        do {
            draft = try PostingRules.billPayment(date: date, memo: String(localized: "Pago \(bill.vendorNumber) · \(bill.vendor?.name ?? "")"),
                                                 amount: amount, payableAccountID: payable.id, paymentAccountID: paymentAccount.id)
        } catch {
            throw BookkeepingError.invalidDocument(error)
        }
        let payment = BillPayment(bill: bill, date: date, amount: amount, method: method, paymentAccountID: paymentAccount.id)
        payment.reference = reference
        let entry = try post(draft, sourceDocumentID: payment.id, save: false)
        insert(payment)
        entry.lines?.forEach { $0.vendorID = bill.vendor?.id }
        payment.journalEntryID = entry.id
        bill.amountPaid += amount
        bill.status = bill.balanceDue == 0 ? .paid : .partiallyPaid
        if bill.balanceDue == 0 { clearSchedule(of: bill) }
        if save { try saveOrRollback() }
        return payment
    }

    /// Registra un gasto pagado al momento: Debe Gastos / Haber cuenta de pago.
    @discardableResult
    public func record(_ expense: Expense, save: Bool = true) throws -> JournalEntry {
        guard !expense.isPosted else { throw BookkeepingError.invalidState(String(localized: "El gasto ya está registrado.")) }
        guard !expense.isVoid else { throw BookkeepingError.invalidState(String(localized: "El gasto está anulado.")) }
        let draft = try expenseDraft(for: expense)
        let entry = try post(draft, sourceDocumentID: expense.id, save: false)
        entry.lines?.forEach { $0.vendorID = expense.vendor?.id; $0.customerID = expense.customer?.id }
        expense.journalEntryID = entry.id
        expense.total = draft.totalCredits
        if save { try saveOrRollback() }
        return entry
    }

    /// Asiento que corresponde a los datos actuales de un gasto: Debe Gastos / Haber cuenta de pago.
    func expenseDraft(for expense: Expense) throws -> JournalEntryDraft {
        guard let paymentAccount = try account(id: expense.paymentAccountID) else { throw BookkeepingError.unknownAccount }
        let lines = try costLines(expense.sortedLines.map { ($0.accountID, $0.amount, $0.details) })
        do {
            return try PostingRules.expense(date: expense.date, memo: String(localized: "Gasto · \(expense.payee)"),
                                            paymentAccountID: paymentAccount.id, lines: lines)
        } catch {
            throw BookkeepingError.invalidDocument(error)
        }
    }

    // MARK: - Antigüedad

    /// Antigüedad de cuentas por cobrar: facturas emitidas con saldo, por cliente, con el saldo que tenían a esa fecha
    /// (QA Hudson, H19): el de hoy más lo cobrado o acreditado después. Las emitidas después no cuentan.
    public func receivablesAging(asOf date: Date = Date(), calendar: Calendar = .current) throws -> AgingReport {
        let limit = Self.endOfDay(date, calendar)
        let items = try fetch(Invoice.self).filter { $0.status != .draft && $0.status != .void && $0.issueDate <= limit }
            .compactMap { invoice -> AgingReport.OpenItem? in
                // Lo que cambió el saldo después de la fecha: cobros posteriores (vivos hoy) y cobros vigentes en esa fecha
                // que se anularon después (hoy ya no restan, entonces sí).
                let paidLater = (invoice.paymentApplications ?? []).reduce(Int64(0)) { sum, application in
                    guard let payment = application.payment else { return sum }
                    let voided = voidDate(of: payment)
                    let appliedNow = voided == nil
                    let appliedThen = payment.date <= limit && (voided.map { $0 > limit } ?? true)
                    return sum + (appliedNow ? application.amount : 0) - (appliedThen ? application.amount : 0)
                }
                let creditedLater = (invoice.creditApplications ?? []).filter { $0.date > limit }.reduce(0) { $0 + $1.amount }
                let balance = invoice.balanceDue + paidLater + creditedLater
                guard balance > 0 else { return nil }
                return AgingReport.OpenItem(party: invoice.customer?.name ?? String(localized: "Sin cliente"), document: invoice.number,
                                            dueDate: invoice.dueDate, balance: balance)
            }
        return ReportBuilder.aging(items: items, asOf: date, calendar: calendar)
    }

    /// Antigüedad de cuentas por pagar: facturas de proveedor registradas con saldo, por proveedor, con el saldo que
    /// tenían a esa fecha (el de hoy más lo pagado después). Las de fecha posterior no cuentan.
    public func payablesAging(asOf date: Date = Date(), calendar: Calendar = .current) throws -> AgingReport {
        let limit = Self.endOfDay(date, calendar)
        let items = try fetch(Bill.self).filter { $0.status != .void && $0.journalEntryID != nil && $0.billDate <= limit }
            .compactMap { bill -> AgingReport.OpenItem? in
                let paidLater = (bill.payments ?? []).filter { $0.date > limit }.reduce(0) { $0 + $1.amount }
                let balance = bill.balanceDue + paidLater
                guard balance > 0 else { return nil }
                return AgingReport.OpenItem(party: bill.vendor?.name ?? String(localized: "Sin proveedor"), document: bill.vendorNumber,
                                            dueDate: bill.dueDate, balance: balance)
            }
        return ReportBuilder.aging(items: items, asOf: date, calendar: calendar)
    }

    // MARK: - Impuestos

    /// Resumen de sales tax del periodo con facturas emitidas (no anuladas) y notas de crédito.
    public func salesTaxSummary(from: Date, to: Date) throws -> SalesTaxSummary {
        let invoices = try fetch(Invoice.self).filter { $0.status != .draft && $0.status != .void }
        var documents = invoices.map { invoice in
            let exempt = invoice.customer?.isTaxExempt ?? false
            let taxes = (invoice.taxLines ?? []).map {
                SalesTaxDocument.Tax(rateID: $0.taxRateID, name: $0.name, rateMillionths: $0.rateMillionths,
                                     taxableBase: $0.taxableBase, amount: $0.amount)
            }
            // Misma base que al emitir: líneas gravables menos su parte proporcional del descuento
            // (con precios con impuesto incluido, la base ya sin impuesto que quedó en el desglose).
            let taxableLines = invoice.sortedLines.filter(\.isTaxable).reduce(0) { $0 + $1.amount }
            let taxableDiscount = invoice.subtotal == 0 ? 0
                : invoice.discount.multiplied(by: taxableLines, dividedRoundingHalfAwayFromZeroBy: invoice.subtotal)
            let grossBase = taxableLines - taxableDiscount
            let base = invoice.pricesIncludeTax ? (invoice.taxLines?.first?.taxableBase ?? grossBase) : grossBase
            return SalesTaxDocument(date: invoice.issueDate, netSales: invoice.netSales,
                                    taxableBase: exempt ? 0 : base, isExempt: exempt, taxes: taxes)
        }
        for note in try fetch(CreditNote.self) {
            guard let invoice = note.invoice else { continue }
            let exempt = invoice.customer?.isTaxExempt ?? false
            // Mismo cálculo que al emitir la nota: tasas con que se emitió la factura y solo la parte gravable de sus líneas.
            let components = try issuedTaxComponents(of: invoice)
            let base = try issuedTaxableBase(of: note, invoice: invoice, components: components)
            var taxes = base > 0 ? SalesTaxCalculator.taxes(onTaxableBase: base, components: components) : []
            // El impuesto es siempre el que se contabilizó (`note.taxTotal`): si el cálculo no da lo mismo (una nota de
            // una versión que calculaba distinto), la diferencia va a la tasa mayor, como el residuo de redondeo.
            if let largest = taxes.indices.max(by: { taxes[$0].component.rateMillionths < taxes[$1].component.rateMillionths }) {
                taxes[largest].amount += note.taxTotal - taxes.reduce(0) { $0 + $1.amount }
            }
            documents.append(SalesTaxDocument(date: note.date, netSales: -note.amount, taxableBase: -base, isExempt: exempt, taxes: taxes.map {
                SalesTaxDocument.Tax(rateID: $0.component.id, name: $0.component.name, rateMillionths: $0.component.rateMillionths,
                                     taxableBase: -$0.taxableBase, amount: -$0.amount)
            }))
        }
        return ReportBuilder.salesTaxSummary(documents: documents, from: from, to: to)
    }

    /// Base gravable con que se contabilizó una nota de crédito: la parte gravable de sus líneas (`creditLines`), sin
    /// línea elegida o con la línea de la factura que dé el impuesto que guardó la nota (la nota no guarda cuál fue).
    /// Antes el reporte tomaba el importe entero como gravable y, en una factura con líneas gravables y no gravables,
    /// restaba más base e impuesto de los contabilizados (auditoría del 23-nov). Si ninguna da su impuesto (una nota
    /// de una versión que calculaba distinto), la de sin línea elegida.
    func issuedTaxableBase(of note: CreditNote, invoice: Invoice, components: [TaxComponent]) throws -> Int64 {
        guard note.isTaxable, !(invoice.customer?.isTaxExempt ?? false) else { return 0 }
        var first: Int64?
        for lineID in [nil] + invoice.sortedLines.map({ Optional($0.id) }) {
            let base = try creditLines(for: invoice, amount: note.amount, isTaxable: true, lineID: lineID)
                .filter(\.isTaxable).reduce(0) { $0 + $1.amount }
            if SalesTaxCalculator.totalTax(onTaxableBase: base, components: components) == note.taxTotal { return base }
            first = first ?? base
        }
        return first ?? note.amount
    }

    /// Pago de sales tax a la agencia: Debe Sales Tax Payable (cuenta de la agencia) / Haber Banco.
    /// No puede superar el saldo pendiente de esa cuenta.
    @discardableResult
    public func paySalesTax(
        to agency: TaxAgency?, amount: Int64, date: Date = Date(), from paymentAccount: Account, reference: String = ""
    ) throws -> JournalEntry {
        let liability = try account(id: agency?.liabilityAccountID) ?? systemAccount(.salesTaxPayable)
        let owed = ReportBuilder.balance(of: liability.ledgerAccount, lines: try ledgerLines())
        guard amount <= owed else { throw BookkeepingError.overpayment(balanceDue: owed) }
        let memo = [String(localized: "Pago de sales tax"), agency?.name, reference.isEmpty ? nil : reference].compactMap { $0 }.joined(separator: " · ")
        let draft: JournalEntryDraft
        do {
            draft = try PostingRules.salesTaxPayment(date: date, memo: memo, amount: amount,
                                                     liabilityAccountID: liability.id, paymentAccountID: paymentAccount.id)
        } catch {
            throw BookkeepingError.invalidDocument(error)
        }
        return try post(draft, sourceDocumentID: agency?.id)
    }

    // MARK: - Auxiliares

    func costLines(_ raw: [(UUID?, Int64, String)]) throws -> [CostLine] {
        try raw.map { accountID, amount, memo in
            guard let accountID else { throw BookkeepingError.unknownAccount }
            return CostLine(accountID: accountID, amount: amount, memo: memo)
        }
    }

    // La numeración (`sequence`, `nextNumber`, `nextDocumentNumber`, `peekDocumentNumber`) y la reparación de números
    // repetidos tras sincronizar están en `Bookkeeper+Numbering.swift`.

    // `audit(_:_:_:_:changes:)` (la bitácora) está en `Bookkeeper+AuditLog.swift`.

    /// Libros en solo lectura: la app lo activa cuando la suscripción terminó (`SubscriptionStore`). Se pueden ver,
    /// exportar y sacar copias, pero ningún servicio de `Bookkeeper` guarda. Las pruebas lo dejan en `false`.
    public static var isReadOnly = false
    /// En solo lectura, la cuenta nunca se ha suscrito (puede empezar la prueba gratis): cambia el texto del error.
    nonisolated(unsafe) public static var readOnlyCanStartTrial = false

    func ensureWritable() throws {
        if Self.isReadOnly { throw BookkeepingError.readOnly }
    }

    /// Guarda sin deshacer si falla (lo hace quien llama): comprueba solo lectura y pone la empresa a lo insertado. En la
    /// copia de `inSaveBatches`, solo comprueba: guarda la tanda.
    func commit() throws {
        try ensureWritable()
        guard !savesDeferred else { return }
        stampInsertedModels()
        try context.save()
    }

    func saveOrRollback() throws {
        do {
            try commit()
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Lo que la copia de `inSaveBatches` no vuelve a buscar en cada registro: su empresa (`scope()`) y las cuentas ya
    /// leídas, por id (leer una cuenta trae también los ids de todas sus líneas, y en una tanda se piden las mismas una
    /// y otra vez; en la tanda no cambia ninguna cuenta).
    final class BatchCache {
        let scope: CompanyScope
        var accounts: [UUID: Account] = [:]

        init(scope: CompanyScope) {
            self.scope = scope
        }
    }

    /// `BatchCache` de la copia de `inSaveBatches`, si sigue siendo para la misma empresa (una copia para otra, con
    /// `forCompany`, busca como siempre).
    var batchCache: BatchCache? {
        guard let savedBatchCache, savedBatchCache.scope.id == companyID else { return nil }
        return savedBatchCache
    }

    /// Cuántos guarda juntos `inSaveBatches`.
    public static let saveBatchSize = 50

    /// Hace `body` con cada elemento y guarda por tandas de `size`, no uno a uno: para registrar cientos de movimientos
    /// seguidos (reglas automáticas, «Aceptar sugeridas») en un tiempo que crezca poco más que con cuántos son. Tras cada
    /// guardado, el asiento siguiente vuelve a leer todas las líneas de sus cuentas (así mantiene SwiftData la relación
    /// inversa `Account.lines`), y guardando uno a uno eso crecía con lo ya registrado en la cuenta del banco. Tampoco
    /// todo de una vez: cada búsqueda mira también lo que está sin guardar.
    /// `body` recibe una copia de este `Bookkeeper` que no guarda, con la empresa ya resuelta y las cuentas que lee
    /// a mano para la siguiente vez (`BatchCache`). Si uno falla (o el guardado de la tanda), la tanda se deshace y se repite uno a
    /// uno guardando cada uno, como antes: los demás quedan hechos y el que falla va a `failures` con su error. Por eso
    /// `body` tiene que poder repetirse con el mismo elemento.
    public func inSaveBatches<Item>(_ items: [Item], size: Int = saveBatchSize,
                                    _ body: (Bookkeeper, Item) throws -> Void) -> (done: [Item], failures: [(Item, any Error)]) {
        var done: [Item] = []
        var failures: [(Item, any Error)] = []
        var batched = self
        batched.savesDeferred = true
        if let scope = try? scope() {
            batched.companyID = scope.id
            batched.savedBatchCache = BatchCache(scope: scope)
        }
        for start in stride(from: 0, to: items.count, by: max(size, 1)) {
            let batch = items[start..<min(start + max(size, 1), items.count)]
            do {
                for item in batch { try body(batched, item) }
                try saveOrRollback()
                done.append(contentsOf: batch)
            } catch {
                context.rollback()
                for item in batch {
                    do {
                        try body(self, item)
                        done.append(item)
                    } catch {
                        context.rollback()
                        failures.append((item, error))
                    }
                }
            }
        }
        return (done, failures)
    }
}

extension JournalLine {
    /// Debe y haber como los leen los cálculos (saldos, reportes, Inicio, el mayor), recortados a ±(tope + 1) con
    /// `Money.clampedToLimit`: un importe imposible que ya esté guardado (de la 1.4, de iCloud o de una copia vieja) no
    /// hace desbordar las sumas ni cierra la app, y se sigue viendo por encima del tope. Los normales no cambian
    /// (revisión del 9-dic).
    public var ledgerDebit: Int64 { Money.clampedToLimit(debit) }
    public var ledgerCredit: Int64 { Money.clampedToLimit(credit) }
}
