import ChirograCore
@testable import ChirograData
import Foundation
import SwiftData
import Testing
@testable import ChirograUI

/// Arreglos de rendimiento de la revisión 2 en las pantallas: la conciliación ya leída que se actualiza al marcar y el
/// resumen diario con una sola lectura del diario. Dan lo mismo que antes.
@MainActor
@Suite("Rendimiento: conciliación al marcar y resumen diario", .serialized)
struct RendimientoPantallasTests {
    let calendar = Calendar.current
    let today = Calendar.current.startOfDay(for: Date())

    func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }

    // MARK: Conciliar

    /// Una conciliación abierta con 60 partidas, dos emparejadas con el banco y algunas ya marcadas.
    func openReconciliation(_ books: Bookkeeper) throws -> Reconciliation {
        let checking = try #require(try books.accounts().first { $0.code == "1010" })
        let supplies = try #require(try books.accounts().first { $0.code == "6500" })
        let income = try #require(try books.accounts().first { $0.code == "4000" })
        try books.recordOpeningBalances(bank: 500_000, on: day(-90))
        for i in 0..<60 {
            let amount = Int64(1_000 + i * 7)
            let lines: [JournalLineDraft] = i % 4 == 0 ? [.debit(checking.id, amount), .credit(income.id, amount)]
                                                       : [.debit(supplies.id, amount), .credit(checking.id, amount)]
            _ = try books.post(JournalEntryDraft(date: day(-80 + i % 30), memo: "Mov \(i)", lines: lines))
        }
        try books.importStatementLines([BankStatementLine(date: day(-79), amount: -1_007, details: "MOV 1", externalID: "b1"),
                                        BankStatementLine(date: day(-78), amount: -1_014, details: "MOV 2", externalID: "b2")],
                                       source: .ofx, into: checking, applyRules: false)
        for transaction in try books.bankInbox(account: checking) {
            if let candidate = try books.matchCandidates(for: transaction).first?.line { try books.match(transaction, to: candidate) }
        }
        let reconciliation = try books.startReconciliation(for: checking, statementDate: day(-10), endingBalance: 123_456)
        try books.setCleared(Array(try books.reconciliationLines(reconciliation).suffix(4)), true, in: reconciliation)
        return reconciliation
    }

    func expectSame(_ a: ReconciliationSnapshot, _ b: ReconciliationSnapshot, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(a.items.map(\.id) == b.items.map(\.id), sourceLocation: sourceLocation)
        #expect(a.items.map(\.isCleared) == b.items.map(\.isCleared), sourceLocation: sourceLocation)
        #expect(a.items.map(\.amount) == b.items.map(\.amount), sourceLocation: sourceLocation)
        #expect(a.summary == b.summary, sourceLocation: sourceLocation)
        #expect(a.suggested.map(\.id) == b.suggested.map(\.id), sourceLocation: sourceLocation)
        #expect(a.clearedText == b.clearedText && a.booksBalance == b.booksBalance, sourceLocation: sourceLocation)
    }

    @Test("Conciliar: marcar actualiza la sesión ya leída igual que volver a leerla")
    func snapshotMarking() throws {
        let container = try ChirograStore.makeContainer(inMemory: true)
        let books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Conciliar LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        let reconciliation = try openReconciliation(books)
        var snapshot = try #require(ReconciliationSnapshot(reconciliation, books: books))
        #expect(snapshot.suggested.count == 2)
        #expect(snapshot.suggested.map(\.id) == (try books.suggestedClearedLines(reconciliation)).map(\.id))
        let ids = snapshot.items.map(\.id)
        // Marcar, desmarcar, las emparejadas, ya marcadas otra vez, todas y ninguna.
        let steps: [([UUID], Bool)] = [([ids[0]], true), ([ids[1], ids[2], ids[0]], true), ([ids[0]], false),
                                       (snapshot.suggested.map(\.id), true), ([ids[5]], false), (Array(ids.suffix(4)), false),
                                       (ids, true), (Array(ids.prefix(10)), false), (ids, false)]
        for (step, cleared) in steps {
            try books.setCleared(step.compactMap { snapshot.lines[$0] }, cleared, in: reconciliation)
            snapshot.setCleared(step, cleared)
            expectSame(snapshot, try #require(ReconciliationSnapshot(reconciliation, books: books)))
        }
        #expect(snapshot.summary.clearedCount == 0 && snapshot.suggested.count == 2)
    }

    @Test("Conciliar: lo marcado en la pantalla no obliga a volver a leer; un asiento nuevo de la cuenta, sí")
    func snapshotStaleness() throws {
        let container = try ChirograStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let books = Bookkeeper(context: context, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Conciliar LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        let reconciliation = try openReconciliation(books)
        let cache = ReconciliationSnapshotCache()
        nonisolated(unsafe) var saved: [Notification] = []
        let observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: context, queue: nil) { saved.append($0) }
        defer { NotificationCenter.default.removeObserver(observer) }
        func lastSave() throws -> Notification { try #require(saved.last) }

        let snapshot = try #require(cache.snapshot(for: reconciliation, books: books))
        // Marcar aquí (guardar y poner la marca en la sesión): no hace falta volver a leerla.
        let first = try #require(snapshot.items.first { !$0.isCleared })
        try books.setCleared([try #require(snapshot.lines[first.id])], true, in: reconciliation)
        cache.setCleared([first.id], true)
        #expect(!cache.isStale(after: try lastSave(), context: context))
        // Marcado por otro lado (sin pasar por la sesión): sí.
        let second = try #require(snapshot.items.first { !$0.isCleared && $0.id != first.id })
        try books.setCleared([try #require(snapshot.lines[second.id])], true, in: reconciliation)
        #expect(cache.isStale(after: try lastSave(), context: context))
        cache.invalidate()
        _ = cache.snapshot(for: reconciliation, books: books)
        // Algo que no toca asientos ni el banco: no.
        books.insert(Customer(name: "Otro"))
        try context.save()
        #expect(!cache.isStale(after: try lastSave(), context: context))
        // Un asiento nuevo de la cuenta: sí.
        let checking = try #require(try books.account(id: reconciliation.accountID))
        let income = try #require(try books.accounts().first { $0.code == "4000" })
        _ = try books.post(JournalEntryDraft(date: day(-20), memo: "Nuevo", lines: [.debit(checking.id, 500), .credit(income.id, 500)]))
        #expect(cache.isStale(after: try lastSave(), context: context))
        // Cambiar el saldo del extracto vuelve a leerla (otra clave).
        let before = try #require(cache.snapshot(for: reconciliation, books: books))
        try books.updateReconciliation(reconciliation, endingBalance: 1)
        let after = try #require(cache.snapshot(for: reconciliation, books: books))
        #expect(after.summary.statementEndingBalance == 1 && before.summary.statementEndingBalance == 123_456)
        #expect(after.items.count == before.items.count + 1)
    }

    // MARK: Resumen diario

    /// `NoticeDigest.plan` de antes: pedía los avisos de cada fecha uno a uno (14 lecturas del diario).
    func planBefore(books: Bookkeeper, now: Date, minutes: Int, basis: AccountingBasis) -> [NoticeDigest.Planned] {
        let today = calendar.startOfDay(for: now)
        var planned: [NoticeDigest.Planned] = []
        for offset in 0..<NoticeDigest.horizonDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(byAdding: .minute, value: minutes, to: day), fire > now,
                  let dayBefore = calendar.date(byAdding: .day, value: -1, to: fire) else { continue }
            let current = (try? books.notices(asOf: fire, calendar: calendar, basis: basis)) ?? []
            let before = Set(((try? books.notices(asOf: dayBefore, calendar: calendar, basis: basis)) ?? []).map(\.id))
            let dueToday: Set<NoticeKind> = [.billDueSoon, .salesTaxDue, .estimatedTaxDue]
            let items = current.filter { notice in
                notice.kind != .documentRenumbered && notice.kind != .recurringGenerated
                    && (!before.contains(notice.id) || (notice.days == 0 && dueToday.contains(notice.kind)))
            }
            let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            let appointments = ((try? books.appointments(in: DateInterval(start: day, end: end), calendar: calendar)) ?? [])
                .filter { $0.status == .scheduled }.count
            let toReviewRaw = BankTransactionStatus.toReview.rawValue
            let plaid = BankSourceKind.plaid.rawValue
            let toReview = offset == 0
                ? (try? books.count(BankTransaction.self, #Predicate { $0.statusRaw == toReviewRaw && $0.sourceRaw == plaid })) ?? 0 : 0
            guard !items.isEmpty || appointments > 0 || toReview > 0 else { continue }
            var lines: [String] = []
            if toReview > 0 {
                lines.append(toReview == 1 ? String(localized: "1 movimiento del banco por revisar.")
                             : String(localized: "\(toReview) movimientos del banco por revisar."))
            }
            lines += items.prefix(3).map { "\($0.title) · \($0.detail)" }
            if items.count > 3 { lines.append(String(localized: "Más avisos en la campana: \(items.count - 3).")) }
            if appointments > 0 { lines.append(String(localized: "Citas de hoy: \(appointments).")) }
            let question = items.isEmpty
                ? String(localized: "¿Qué citas tengo hoy?")
                : String(localized: "Tengo estos avisos hoy: \(items.prefix(5).map(\.title).joined(separator: "; ")). ¿Qué hago primero?")
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            let key = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            planned.append(.init(identifier: NoticeDigest.identifierPrefix + key, fireDate: fire, title: String(localized: "Resumen de hoy"),
                                 body: lines.joined(separator: "\n"), question: question))
        }
        return planned
    }

    @Test("Resumen diario: lo mismo que pidiendo los avisos de cada día uno a uno")
    func digestSameAsBefore() throws {
        let container = try ChirograStore.makeContainer(inMemory: true)
        try SampleData.populate(container.mainContext, today: today)
        let books = Bookkeeper(context: container.mainContext)
        var nonEmpty = 0
        for basis in AccountingBasis.allCases {
            for start in [-25, -12, -3, 0, 5] {
                for (hour, minutes) in [(7, 9 * 60), (23, 8 * 60 + 30), (0, 0)] {
                    let now = calendar.date(byAdding: .hour, value: hour, to: day(start))!
                    let plan = NoticeDigest.plan(books: books, now: now, minutes: minutes, basis: basis)
                    #expect(plan == planBefore(books: books, now: now, minutes: minutes, basis: basis))
                    nonEmpty += plan.isEmpty ? 0 : 1
                }
            }
        }
        #expect(nonEmpty > 10)
    }

    @Test("Resumen diario: una lectura del diario para la semana (antes, 14), con 3.000 asientos")
    func digestReadsOnce() throws {
        let container = try ChirograStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let books = Bookkeeper(context: context, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Volumen LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        let companyID = try books.resolvedCompanyID()
        let accounts = try books.accounts()
        let checking = try #require(accounts.first { $0.code == "1010" })
        let income = try #require(accounts.first { $0.code == "4000" })
        let expense = try #require(accounts.first { $0.code == "6500" })
        for i in 0..<3_000 {
            let entry = JournalEntry(number: i + 1, date: day(-(i % 400) - 1), memo: "Mov \(i)", source: .manual)
            entry.companyID = companyID
            context.insert(entry)
            let amount = Int64(1_000 + i % 97)
            let sale = i % 3 == 0
            for line in [JournalLine(account: sale ? checking : expense, debit: amount, credit: 0, order: 0),
                         JournalLine(account: sale ? income : checking, debit: 0, credit: amount, order: 1)] {
                line.companyID = companyID
                line.entry = entry
                context.insert(line)
            }
        }
        try context.save()
        // Cuántas veces se lee el diario entero. Antes se comparaba el tiempo de la semana con el de una fecha, pero desde
        // el 10-dic (revisión externa (3), punto 6) los avisos solo leen el diario cerca del pago al IRS: lejos de él,
        // ninguna fecha lo lee y la semana cuesta lo que sus 14 fechas sin diario. Contar no depende de eso ni de la máquina.
        func diaryReads(_ work: () -> Void) -> Int {
            let reads = DiaryReads()
            DiaryReads.$current.withValue(reads) { work() }
            return reads.count
        }
        // Una semana que acaba unos días antes del pago al IRS que toca: cada fecha lee el diario.
        let due = try #require(EstimatedTaxCalendar.focus(today: today, isPaid: { _ in false }, calendar: calendar)).due
        let tenDaysBefore = try #require(calendar.date(byAdding: .day, value: -10, to: due))
        let now = try #require(calendar.date(byAdding: .hour, value: 7, to: tenDaysBefore))
        #expect(diaryReads { _ = try? books.notices(asOf: now, basis: .accrual) } == 1)
        // Antes, 14 (una por fecha); ahora, una para toda la semana.
        #expect(diaryReads { _ = NoticeDigest.plan(books: books, now: now, minutes: 8 * 60, basis: .accrual) } == 1)
        // Lejos del pago, ninguna.
        let far = try #require(calendar.date(byAdding: .day, value: -40, to: due))
        #expect(diaryReads { _ = NoticeDigest.plan(books: books, now: far, minutes: 8 * 60, basis: .accrual) } == 0)
    }
}
