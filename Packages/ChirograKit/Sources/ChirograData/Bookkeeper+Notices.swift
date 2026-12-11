import ChirograCore
import Foundation
import SwiftData

/// Tipo de aviso de la campana.
public enum NoticeKind: String, CaseIterable, Sendable {
    /// Factura de venta vencida con saldo.
    case overdueInvoice
    /// Factura por pagar que vence en los próximos 7 días (sin pago programado).
    case billDueSoon
    /// Pago programado para hoy o antes, aún sin registrar.
    case scheduledPaymentDue
    /// Gasto o factura generado por una plantilla recurrente en los últimos 7 días.
    case recurringGenerated
    /// Sales tax por declarar: la fecha límite de la agencia cae en los próximos 15 días y hay saldo.
    case salesTaxDue
    /// Factura, nota de crédito o estimado al que se le cambió el número en los últimos 30 días porque otro aparato
    /// emitió el mismo (`resolveNumberCollisions`): por si ya se le mandó al cliente con el número de antes.
    case documentRenumbered
    /// 1.4: gasto del mes por encima de lo presupuestado en una categoría (el presupuesto del año fiscal de hoy).
    case budgetExceeded
    /// 1.4: pago estimado al IRS (1040-ES) que vence en los próximos 15 días con algo por apartar y sin pagar.
    case estimatedTaxDue
    /// 1.4: cita hecha en los últimos 30 días sin factura ni presupuesto («Por facturar» de la agenda).
    case appointmentToInvoice
    /// 1.5: un banco conectado pide volver a entrar (cambió la contraseña o el banco lo pide cada cierto tiempo): sin eso
    /// dejan de llegar movimientos.
    case bankNeedsLogin
}

/// Aviso calculado a partir de los datos. La UI pone el texto (el nombre y el importe vienen aquí).
public struct Notice: Identifiable, Hashable, Sendable {
    /// Clave estable (tipo + documento + fecha): con ella se marca leído o descartado.
    public var id: String
    public var kind: NoticeKind
    /// Fecha relevante: vencimiento, pago programado, repetición o fecha límite.
    public var date: Date
    /// Días hasta `date` desde hoy (negativo si ya pasó).
    public var days: Int
    public var amount: Int64
    /// Cliente, proveedor, beneficiario o agencia.
    public var party: String
    /// Número de documento («F-1038», «B-221»), si lo hay.
    public var reference: String
    /// Documento al que lleva el aviso (factura, factura por pagar, gasto o agencia).
    public var documentID: UUID?
    /// Para `recurringGenerated`: el gasto se creó sin asiento y hay que confirmarlo.
    public var needsConfirmation: Bool = false
    public var isRead: Bool = false
    /// Para `documentRenumbered`: el número de antes (`reference` es el nuevo) y el tipo de documento.
    public var previousReference: String = ""
    public var documentKind: DocumentKind?
}

/// Avisos a varias fechas seguidas: el resumen diario pide los de 14 momentos (cada día de la semana y el día antes).
/// Todas las fechas comparten una sola lectura del diario para los presupuestos y los impuestos estimados, y una fecha ya
/// pedida no se vuelve a calcular: antes cada una leía el diario entero (con 10.000 asientos, unos 21 s tras cada
/// cambio). Da lo mismo que `Bookkeeper.notices(asOf:calendar:basis:)` en cada fecha. Vive lo que dura una llamada,
/// como `LedgerReading`: no guarda nada entre una y otra, así que no puede quedar vieja.
@MainActor
public final class NoticeReading {
    private let books: Bookkeeper
    private let calendar: Calendar
    private let reading: LedgerReading
    private var computed: [Date: [Notice]] = [:]

    init(_ books: Bookkeeper, calendar: Calendar, basis: AccountingBasis) {
        self.books = books
        self.calendar = calendar
        reading = LedgerReading(books, basis: basis)
    }

    public func notices(asOf date: Date) throws -> [Notice] {
        if let done = computed[date] { return done }
        let notices = try books.notices(asOf: date, calendar: calendar, reading: reading)
        computed[date] = notices
        return notices
    }
}

/// Periodo de declaración de sales tax de una agencia y su fecha límite.
public struct SalesTaxFilingPeriod: Sendable, Equatable {
    public var start: Date
    /// Último día del periodo.
    public var end: Date
    public var deadline: Date
}

// MARK: - Avisos (campana)

extension Bookkeeper {
    /// Día del mes siguiente al periodo en que vence la declaración de sales tax (Texas y la mayoría de estados: el 20).
    public static let salesTaxFilingDueDay = 20
    static let billDueSoonDays = 7
    static let recentRecurringDays = 7
    static let salesTaxNoticeDays = 15

    static let estimatedTaxNoticeDays = 15
    static let appointmentToInvoiceDays = 30

    /// Avisos actuales, de los más urgentes a los menos. No incluye los descartados. `basis`: la de los reportes, para
    /// el presupuesto y la ganancia de los impuestos estimados (como en sus pantallas).
    public func notices(asOf date: Date = Date(), calendar: Calendar = .current, basis: AccountingBasis = .accrual) throws -> [Notice] {
        try notices(asOf: date, calendar: calendar, reading: LedgerReading(self, basis: basis))
    }

    /// Para avisos a varias fechas seguidas (el resumen diario): `NoticeReading`.
    public func noticeReading(calendar: Calendar = .current, basis: AccountingBasis = .accrual) -> NoticeReading {
        NoticeReading(self, calendar: calendar, basis: basis)
    }

    /// Con `reading`, varias fechas comparten una sola lectura del diario (`NoticeReading`).
    func notices(asOf date: Date, calendar: Calendar, reading: LedgerReading) throws -> [Notice] {
        let today = calendar.startOfDay(for: date)
        func days(to day: Date) -> Int { calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: day)).day ?? 0 }
        var notices: [Notice] = []

        for invoice in try fetch(Invoice.self) {
            guard let overdue = invoice.daysOverdue(asOf: date, calendar: calendar) else { continue }
            notices.append(Notice(id: "overdueInvoice:\(invoice.id.uuidString)", kind: .overdueInvoice, date: invoice.dueDate, days: -overdue,
                                  amount: invoice.balanceDue, party: invoice.customer?.name ?? "", reference: invoice.number, documentID: invoice.id))
        }

        for bill in try fetch(Bill.self) where bill.isOpen && bill.journalEntryID != nil && bill.balanceDue > 0 {
            if let scheduled = bill.scheduledPaymentDate {
                guard calendar.startOfDay(for: scheduled) <= today else { continue }
                notices.append(Notice(id: "scheduledPayment:\(bill.id.uuidString):\(Self.dayKey(scheduled, calendar))", kind: .scheduledPaymentDue,
                                      date: scheduled, days: days(to: scheduled), amount: bill.balanceDue, party: bill.vendor?.name ?? "",
                                      reference: bill.vendorNumber, documentID: bill.id))
            } else {
                let until = days(to: bill.dueDate)
                guard (0...Self.billDueSoonDays).contains(until) else { continue }
                notices.append(Notice(id: "billDue:\(bill.id.uuidString):\(Self.dayKey(bill.dueDate, calendar))", kind: .billDueSoon,
                                      date: bill.dueDate, days: until, amount: bill.balanceDue, party: bill.vendor?.name ?? "",
                                      reference: bill.vendorNumber, documentID: bill.id))
            }
        }

        let recentStart = calendar.date(byAdding: .day, value: -(Self.recentRecurringDays - 1), to: today) ?? today
        func isRecent(_ day: Date?) -> Bool {
            guard let day else { return false }
            let start = calendar.startOfDay(for: day)
            return start >= recentStart && start <= today
        }
        for expense in try fetch(Expense.self) where expense.recurringTemplateID != nil && !expense.isVoid && isRecent(expense.recurrenceDate) {
            notices.append(Notice(id: "recurring:\(expense.id.uuidString)", kind: .recurringGenerated, date: expense.recurrenceDate ?? expense.date,
                                  days: days(to: expense.date), amount: expense.total, party: expense.payee, reference: "",
                                  documentID: expense.id, needsConfirmation: !expense.isPosted))
        }
        for bill in try fetch(Bill.self) where bill.recurringTemplateID != nil && bill.status != .void && isRecent(bill.recurrenceDate) {
            notices.append(Notice(id: "recurring:\(bill.id.uuidString)", kind: .recurringGenerated, date: bill.recurrenceDate ?? bill.billDate,
                                  days: days(to: bill.billDate), amount: bill.total, party: bill.vendor?.name ?? "", reference: bill.vendorNumber,
                                  documentID: bill.id))
        }

        // Solo las líneas de la cuenta de sales tax, y solo si toca avisar: con muchas empresas (lista de empresas), leer
        // todo el diario de cada una para esto tardaba segundos.
        for agency in try fetch(TaxAgency.self) where !agency.isArchived {
            let period = try lastSalesTaxFilingPeriod(for: agency, asOf: date, calendar: calendar)
            let until = days(to: period.deadline)
            guard (0...Self.salesTaxNoticeDays).contains(until) else { continue }
            let liability = try account(id: agency.liabilityAccountID) ?? systemAccount(.salesTaxPayable)
            let owed = postedBalance(of: liability, asOf: Self.endOfDay(period.end, calendar))
            guard owed > 0 else { continue }
            notices.append(Notice(id: "salesTax:\(agency.id.uuidString):\(Self.dayKey(period.end, calendar))", kind: .salesTaxDue,
                                  date: period.deadline, days: until, amount: owed, party: agency.name, reference: "", documentID: agency.id))
        }

        // Una sola lectura del diario para los dos (y solo si alguno la pide).
        notices += try budgetNotices(asOf: date, calendar: calendar, reading: reading)
        notices += try estimatedTaxNotices(asOf: date, calendar: calendar, reading: reading)

        // Citas hechas sin facturar de los últimos 30 días (las de hoy, también).
        if let from = calendar.date(byAdding: .day, value: -Self.appointmentToInvoiceDays, to: today),
           let to = calendar.date(byAdding: .day, value: 1, to: today) {
            let names = Dictionary(try fetch(Customer.self).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            for occurrence in try appointments(in: DateInterval(start: from, end: to), calendar: calendar)
            where occurrence.isPendingInvoice && occurrence.start <= date {
                let appointment = occurrence.appointment
                notices.append(Notice(id: "appointment:\(occurrence.id)", kind: .appointmentToInvoice, date: occurrence.start,
                                      days: days(to: occurrence.start), amount: 0,
                                      party: appointment.customerID.flatMap { names[$0] } ?? appointment.title,
                                      reference: appointment.title, documentID: appointment.id))
            }
        }

        // Números cambiados por una colisión entre aparatos (`Bookkeeper+Numbering.swift`).
        let renumberStart = calendar.date(byAdding: .day, value: -Self.renumberNoticeDays, to: today) ?? today
        let renumberAction = Self.renumberAction
        let renumbers = try fetch(AuditEvent.self, #Predicate { $0.action == renumberAction && $0.date >= renumberStart })
        for event in renumbers {
            guard let id = event.entityID, let numbers = event.renumbered else { continue }
            var notice = Notice(id: "renumber:\(event.id.uuidString)", kind: .documentRenumbered, date: event.date, days: days(to: event.date),
                                amount: 0, party: "", reference: numbers.new, documentID: id)
            notice.previousReference = numbers.old
            switch event.subjectEntity {
            case AuditSubject.invoice.rawValue:
                guard let invoice = try fetch(Invoice.self, #Predicate { $0.id == id }, limit: 1).first else { continue }
                notice.documentKind = .invoice
                notice.amount = invoice.total
                notice.party = invoice.customer?.name ?? ""
            case Self.creditNoteSubject:
                guard let note = try fetch(CreditNote.self, #Predicate { $0.id == id }, limit: 1).first else { continue }
                notice.documentKind = .creditNote
                notice.amount = note.total
                notice.party = note.invoice?.customer?.name ?? ""
                notice.documentID = note.invoice?.id
            case AuditSubject.estimate.rawValue:
                guard let estimate = try fetch(Estimate.self, #Predicate { $0.id == id }, limit: 1).first else { continue }
                notice.documentKind = .estimate
                notice.amount = estimate.total
                notice.party = estimate.customer?.name ?? ""
            default:
                continue  // Los asientos: solo en la bitácora.
            }
            notices.append(notice)
        }

        // Bancos que piden volver a entrar: uno por banco y por día en que dejó de traer (si se descarta y vuelve a pasar
        // otro día, sale otra vez). `reference`: las cuentas de los libros a las que ya no llega nada.
        let needsLogin = BankConnectionStatus.needsLogin.rawValue
        for connection in try fetch(BankConnection.self, #Predicate { $0.statusRaw == needsLogin }) {
            let connectionID: UUID? = connection.id
            let accountIDs = Set(try fetch(BankFeed.self, #Predicate { $0.connectionID == connectionID }).compactMap(\.accountID))
            let names = try accounts().filter { accountIDs.contains($0.id) }.map(\.maskedName).sorted()
            let since = connection.lastSyncAt ?? connection.connectedAt
            notices.append(Notice(id: "bankLogin:\(connection.id.uuidString):\(Self.dayKey(since, calendar))", kind: .bankNeedsLogin,
                                  date: since, days: 0, amount: 0, party: connection.institutionName,
                                  reference: ListFormatter.localizedString(byJoining: names), documentID: connection.id))
        }

        let states = Dictionary(try fetch(NoticeState.self).map { ($0.key, $0) }, uniquingKeysWith: { a, b in a.updatedAt > b.updatedAt ? a : b })
        return notices
            .filter { !(states[$0.id]?.isDismissed ?? false) }
            .map { notice in
                var notice = notice
                notice.isRead = states[notice.id]?.isRead ?? false
                return notice
            }
            .sorted { ($0.kind.priority, $0.days, $0.id) < ($1.kind.priority, $1.days, $1.id) }
    }

    /// Categorías de gasto del mes de `date` por encima de lo presupuestado (el presupuesto del año fiscal que lo contiene;
    /// con varios, el primero de `budgets()`). Sin presupuesto, nada.
    private func budgetNotices(asOf date: Date, calendar: Calendar, reading: LedgerReading) throws -> [Notice] {
        for budget in try budgets() {
            let months = try months(ofFiscalYear: budget.fiscalYear, calendar: calendar)
            guard let month = months.firstIndex(where: { $0.start <= date && date <= $0.end }) else { continue }
            let report = try budgetVsActual(budget, grouping: .month, calendar: calendar, reading: reading)
            let key = Self.dayKey(months[month].start, calendar).prefix(7)
            return report.expenses.compactMap { row in
                guard month < row.budget.count, row.budget[month] > 0,
                      row.actual[month] > row.budget[month] else { return nil }
                return Notice(id: "budget:\(budget.id.uuidString):\(row.account.id.uuidString):\(key)", kind: .budgetExceeded,
                              date: months[month].end, days: 0, amount: row.actual[month] - row.budget[month],
                              party: row.account.name, reference: budget.name, documentID: budget.id)
            }
        }
        return []
    }

    /// El pago estimado al IRS que toca, si vence en los próximos 15 días, queda algo por apartar y no está pagado. Solo
    /// con la tarjeta de impuestos estimados a la vista (por defecto, no en S-corp ni C-corp).
    private func estimatedTaxNotices(asOf date: Date, calendar: Calendar, reading: LedgerReading) throws -> [Notice] {
        let shown = try estimatedTaxSetting()?.showsCard ?? ![.sCorp, .cCorp].contains(company()?.entityType ?? .soleProprietorship)
        guard shown else { return [] }
        // Antes de leer el diario: el pago que toca (como `estimatedTaxSummary`) solo da aviso si vence en los próximos
        // 15 días, y el resto del año la campana no tiene por qué leer el diario entero en cada dibujo de Inicio.
        let paid = Set(try estimatedTaxPayments().map { [$0.taxYear, $0.period] })
        guard let focus = EstimatedTaxCalendar.focus(today: date, isPaid: { paid.contains([$0.year, $0.number]) }, calendar: calendar),
              (0...Self.estimatedTaxNoticeDays).contains(calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: focus.due).day ?? 0)
        else { return [] }
        guard let summary = try estimatedTaxSummary(today: date, calendar: calendar, reading: reading),
              (0...Self.estimatedTaxNoticeDays).contains(summary.daysLeft), !summary.focus.isPaid else { return [] }
        let owed = summary.focus.toSetAside - summary.focus.paid
        guard owed > 0 else { return [] }
        let due = summary.focus.period.due
        return [Notice(id: "estimatedTax:\(Self.dayKey(due, calendar))", kind: .estimatedTaxDue, date: due, days: summary.daysLeft,
                       amount: owed, party: "IRS", reference: "1040-ES")]
    }

    /// Avisos sin leer (para el globo de la campana).
    public func unreadNoticeCount(asOf date: Date = Date(), calendar: Calendar = .current) throws -> Int {
        try notices(asOf: date, calendar: calendar).filter { !$0.isRead }.count
    }

    public func markNoticeRead(_ id: String) throws {
        try noticeState(id).isRead = true
        try saveOrRollback()
    }

    public func markAllNoticesRead(asOf date: Date = Date(), calendar: Calendar = .current) throws {
        for notice in try notices(asOf: date, calendar: calendar) where !notice.isRead { try noticeState(notice.id).isRead = true }
        try saveOrRollback()
    }

    /// Descarta un aviso: no vuelve a salir (un aviso nuevo del mismo documento, con otra fecha, sí).
    public func dismissNotice(_ id: String) throws {
        let state = try noticeState(id)
        state.isDismissed = true
        state.isRead = true
        try saveOrRollback()
    }

    private func noticeState(_ key: String) throws -> NoticeState {
        let state = try fetch(NoticeState.self, #Predicate { $0.key == key }).first ?? {
            let created = NoticeState(key: key)
            insert(created)
            return created
        }()
        state.updatedAt = Date()
        return state
    }

    // MARK: Periodos de sales tax

    /// Periodo de declaración (según la frecuencia de la agencia) que contiene `date`, con su fecha límite
    /// (el día `salesTaxFilingDueDay` del mes siguiente al cierre del periodo).
    public func salesTaxFilingPeriod(for agency: TaxAgency, containing date: Date, calendar: Calendar = .current) -> SalesTaxFilingPeriod {
        Self.salesTaxFilingPeriod(agency.filingFrequency, containing: date, calendar: calendar)
    }

    /// Lo mismo con la frecuencia sola (Impuestos e Inicio, que no declaran por una agencia concreta).
    public static func salesTaxFilingPeriod(_ frequency: FilingFrequency, containing date: Date,
                                            calendar: Calendar = .current) -> SalesTaxFilingPeriod {
        let months: Int
        switch frequency {
        case .monthly: months = 1
        case .quarterly: months = 3
        case .annual: months = 12
        }
        let components = calendar.dateComponents([.year, .month], from: date)
        let month = components.month ?? 1
        let startMonth = ((month - 1) / months) * months + 1
        let start = calendar.date(from: DateComponents(year: components.year, month: startMonth, day: 1)) ?? date
        let nextStart = calendar.date(byAdding: .month, value: months, to: start) ?? start
        let end = calendar.date(byAdding: .day, value: -1, to: nextStart) ?? start
        let deadline = calendar.date(bySetting: .day, value: Self.salesTaxFilingDueDay, of: nextStart)
            ?? calendar.date(byAdding: .day, value: Self.salesTaxFilingDueDay - 1, to: nextStart) ?? nextStart
        return SalesTaxFilingPeriod(start: start, end: end, deadline: calendar.startOfDay(for: deadline))
    }

    /// Último periodo ya terminado a `date` (el que toca declarar).
    public func lastSalesTaxFilingPeriod(for agency: TaxAgency, asOf date: Date, calendar: Calendar = .current) throws -> SalesTaxFilingPeriod {
        let current = salesTaxFilingPeriod(for: agency, containing: date, calendar: calendar)
        let previousDay = calendar.date(byAdding: .day, value: -1, to: current.start) ?? current.start
        return salesTaxFilingPeriod(for: agency, containing: previousDay, calendar: calendar)
    }

    /// El periodo que contiene `date` y los `count − 1` anteriores, del más reciente al más antiguo (menú de periodo de
    /// Impuestos: antes eran siempre trimestres; Eric, Beta Family, build 55).
    public static func salesTaxFilingPeriods(_ frequency: FilingFrequency, containing date: Date, count: Int,
                                             calendar: Calendar = .current) -> [SalesTaxFilingPeriod] {
        var periods: [SalesTaxFilingPeriod] = []
        var day = date
        for _ in 0..<max(count, 0) {
            let period = salesTaxFilingPeriod(frequency, containing: day, calendar: calendar)
            periods.append(period)
            day = calendar.date(byAdding: .day, value: -1, to: period.start) ?? period.start
        }
        return periods
    }

    static func dayKey(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func endOfDay(_ date: Date, _ calendar: Calendar) -> Date {
        calendar.date(byAdding: DateComponents(day: 1, second: -1), to: calendar.startOfDay(for: date)) ?? date
    }
}

extension NoticeKind {
    /// Orden en la campana: lo de hoy y lo vencido primero.
    var priority: Int {
        switch self {
        case .scheduledPaymentDue: 0
        case .overdueInvoice: 1
        case .salesTaxDue: 2
        case .billDueSoon: 3
        case .recurringGenerated: 4
        case .documentRenumbered: 1
        case .estimatedTaxDue: 2
        case .budgetExceeded: 3
        case .appointmentToInvoice: 4
        case .bankNeedsLogin: 0
        }
    }
}

extension TaxAgency {
    /// `filingFrequencyRaw` leído; si no se reconoce, trimestral (el valor por omisión del modelo).
    public var filingFrequency: FilingFrequency { FilingFrequency(rawValue: filingFrequencyRaw) ?? .quarterly }
}

extension FilingFrequency {
    /// Periodo con que Impuestos e Inicio muestran el sales tax (Eric, Beta Family, build 55: el periodo de la agencia
    /// no cambiaba nada). Las cifras suman todas las agencias, así que con varias de frecuencias distintas manda la
    /// primera sin archivar en el orden recibido (las dos pantallas las piden por nombre); sin ninguna, trimestral.
    public static func shownForSalesTax(_ agencies: [TaxAgency]) -> FilingFrequency {
        agencies.first { !$0.isArchived }?.filingFrequency ?? .quarterly
    }
}
