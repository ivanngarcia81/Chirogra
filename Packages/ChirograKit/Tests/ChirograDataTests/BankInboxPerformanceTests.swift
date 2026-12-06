import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// La bandeja «Por revisar» con un banco conectado: cientos de movimientos y miles de líneas en la cuenta. Las propuestas
/// de todas las filas tienen que salir rápido: en los builds 76 y 77 la pantalla se colgaba y iOS cerraba la app (cada
/// movimiento hacía unas 7 búsquedas y recorría todas las líneas de la cuenta con su asiento).
@MainActor
@Suite("Banca: la bandeja grande no se cuelga")
struct BankInboxPerformanceTests {
    let container: ModelContainer
    let books: Bookkeeper
    let checking: Account
    let inbox: [BankTransaction]

    init() throws {
        container = try ChirograStore.makeContainer(inMemory: true)
        books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Banco LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        checking = try #require(try books.accounts().first { $0.code == "1010" })
        let supplies = try #require(try books.accounts().first { $0.code == "6500" })
        let today = Calendar.current.startOfDay(for: Date())
        func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: today)! }
        // 1.500 pagos desde la cuenta en dos años, con 300 importes distintos: 150 asientos de 10 pagos cada uno (un
        // asiento por pago tardaba minutos en armar la prueba).
        let checkingID = checking.id
        for entry in 0..<150 {
            let amounts = (0..<10).map { Int64(1_000 + ((entry * 10 + $0) % 300) * 7) }
            let lines: [JournalLineDraft] = amounts.map { .credit(checkingID, $0) } + [.debit(supplies.id, amounts.reduce(0, +))]
            _ = try books.post(JournalEntryDraft(date: day(-(entry * 700 / 150)), memo: "Pagos \(entry)", source: .manual, lines: lines))
        }
        // 800 movimientos del banco por revisar (dos años de un banco conectado).
        var lines = (0..<800).map { i in
            BankStatementLine(date: day(-(i % 700) - i % 3), amount: -Int64(1_000 + (i % 300) * 7), details: "COMPRA \(i)",
                              externalID: "x\(i)")
        }
        // Y 20 que repiten importe y fecha de otros: compiten por la misma línea.
        lines += (0..<20).map { i in
            BankStatementLine(date: day(-(i % 700) - i % 3 + 1), amount: -Int64(1_000 + (i % 300) * 7), details: "OTRA \(i)",
                              externalID: "y\(i)")
        }
        try books.importStatementLines(lines, source: .plaid, into: checking)
        inbox = try books.bankInbox(account: checking)
    }

    @Test("Las propuestas de 820 movimientos salen en menos de un segundo e iguales que una a una")
    func bigInbox() throws {
        #expect(inbox.count == 820)
        let clock = ContinuousClock()
        let index = BankMatchIndex(books: books)
        var together: [[UUID]] = []
        let elapsed = try clock.measure { together = try inbox.map { try index.candidates(for: $0).map(\.line.id) } }
        print("bandeja grande: \(elapsed) para \(inbox.count) movimientos")
        #expect(elapsed < .seconds(1), "las propuestas de \(inbox.count) movimientos tardaron \(elapsed)")
        #expect(together.contains { !$0.isEmpty })
        let oneByOne = try inbox.prefix(60).map { try books.matchCandidates(for: $0).map(\.line.id) }
        #expect(Array(together.prefix(60)) == oneByOne)
    }

    @Test("Aceptar sugeridas: una línea emparejada no se propone a otro movimiento del mismo importe")
    func takenLines() throws {
        let index = BankMatchIndex(books: books)
        let first = try #require(inbox.first { (try? index.candidates(for: $0).isEmpty) == false })
        let line = try #require(try index.candidates(for: first).first?.line)
        let rivals = inbox.filter { $0.id != first.id && (try? index.candidates(for: $0).contains { $0.line.id == line.id }) == true }
        #expect(!rivals.isEmpty)
        try books.match(first, to: line)
        index.take(line)
        for rival in rivals {
            #expect(try !index.candidates(for: rival).contains { $0.line.id == line.id })
            #expect(try index.candidates(for: rival).map(\.line.id) == books.matchCandidates(for: rival).map(\.line.id))
        }
    }
}
