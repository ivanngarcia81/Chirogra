import ChirograCore
@testable import ChirograData
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import ChirograUI

/// Inicio con un diario grande (dos años, 3.000 líneas). Cada propiedad de Inicio volvía a armar el libro mayor
/// (recorrer todas las líneas con su asiento) y a calcular el apartado para impuestos: un solo dibujo armaba el libro
/// mayor 85 veces y, con 6.000 líneas, tardaba 9 s en Debug. Ahora se arma una vez cada vez que se evalúa `body`.
@MainActor
@Suite("Inicio con un diario grande")
struct HomePerformanceTests {
    @Test("Dibujar Inicio cuesta unas pocas lecturas del diario, no decenas")
    func draw() throws {
        let container = try ChirograStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let books = Bookkeeper(context: context, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Grande LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        let accounts = try books.accounts()
        let checking = try #require(accounts.first { $0.code == "1010" })
        let income = try #require(accounts.first { $0.type == .income && $0.isPostable })
        let supplies = try #require(accounts.first { $0.code == "6500" })
        // 1.500 asientos (un cobro y dos gastos de cada tres), guardados de una vez: con `post`, uno a uno, tardaría minutos.
        let companyID = try books.resolvedCompanyID()
        let today = Calendar.current.startOfDay(for: Date())
        for i in 0..<1_500 {
            let date = try #require(Calendar.current.date(byAdding: .day, value: -(i % 730), to: today))
            let entry = JournalEntry(number: i + 1, date: date, memo: "Asiento \(i)", source: .manual)
            let isSale = i % 3 == 0
            let amount: Int64 = isSale ? 5_000 : 1_000
            let lines = [JournalLine(account: checking, debit: isSale ? amount : 0, credit: isSale ? 0 : amount, order: 0),
                         JournalLine(account: isSale ? income : supplies, debit: isSale ? 0 : amount, credit: isSale ? amount : 0, order: 1)]
            entry.companyID = companyID
            context.insert(entry)
            for line in lines {
                line.companyID = companyID
                line.entry = entry
                context.insert(line)
            }
        }
        try context.save()

        func render() -> Bool {
            ImageRenderer(content: HomeView().environment(\.macReportInspectorEnabled, false).modelContainer(container)
                .frame(width: 1_000, height: 844)).nsImage != nil
        }
        #expect(render())
        let clock = ContinuousClock()
        var read = Duration.seconds(1_000), elapsed = Duration.seconds(1_000)
        for _ in 0..<2 {
            read = min(read, try clock.measure { _ = try books.ledgerLines() })
            elapsed = min(elapsed, clock.measure { _ = render() })
        }
        // Un dibujo evalúa `body` un par de veces, y la campana y la tarjeta del apartado leen el diario por su cuenta:
        // cuesta unas 4 lecturas del diario. Antes, unas 19.
        #expect(elapsed < read * 10, "Dibujar Inicio tardó \(elapsed); leer el diario, \(read)")
    }
}
