import ChirograCore
import Foundation
import SwiftData
import Testing
@testable import ChirograData

/// 1.5, canvas página 3: el PDF del extracto de un mes queda en los libros, uno por cuenta y mes, y entra en el paquete
/// del contador del periodo.
@MainActor
@Suite("Extractos en PDF")
struct BankStatementPDFTests {
    let container: ModelContainer
    let books: Bookkeeper
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }

    init() throws {
        container = try ChirograStore.makeContainer(inMemory: true)
        books = Bookkeeper(context: container.mainContext, actor: "Pruebas")
        _ = try books.setUpCompany(legalName: "Sparkle Cleaning LLC", entityType: .llc, state: "TX",
                                   locale: Locale(identifier: "es_US"))
    }

    func day(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: month, day: day))! }

    func checking() throws -> Account {
        try #require(try books.accounts().first { $0.subtype == .bank })
    }

    @Test("Uno por cuenta y mes: el nuevo sustituye al anterior")
    func replacesSameMonth() throws {
        let account = try checking()
        try books.saveBankStatement(accountID: account.id, plaidStatementID: "st-1", periodEnd: day(11, 30),
                                    filename: "nov.pdf", data: Data("%PDF-1".utf8), calendar: calendar)
        try books.saveBankStatement(accountID: account.id, periodEnd: day(10, 31), filename: "oct.pdf",
                                    data: Data("%PDF-oct".utf8), calendar: calendar)
        // Adjuntado después, el de noviembre sustituye al del banco.
        try books.saveBankStatement(accountID: account.id, periodEnd: day(11, 28), filename: "nov-adjunto.pdf",
                                    data: Data("%PDF-2".utf8), calendar: calendar)

        let all = try books.bankStatements(accountID: account.id)
        #expect(all.map(\.filename) == ["nov-adjunto.pdf", "oct.pdf"])
        let november = try #require(try books.bankStatement(accountID: account.id, periodEnd: day(11, 30), calendar: calendar))
        #expect(november.plaidStatementID.isEmpty)
        #expect(november.data == Data("%PDF-2".utf8))
        #expect(november.periodStart == day(11, 1))
        #expect(try books.bankStatement(accountID: account.id, periodEnd: day(9, 30), calendar: calendar) == nil)
        #expect(throws: BankStatementPDFError.self) {
            try books.saveBankStatement(accountID: account.id, periodEnd: day(9, 30), filename: "vacio.pdf", data: Data(),
                                        calendar: calendar)
        }
    }

    @Test("Entran en el paquete del contador los del periodo")
    func inAccountantPackage() throws {
        let account = try checking()
        try books.saveBankStatement(accountID: account.id, periodEnd: day(11, 30), filename: "nov.pdf",
                                    data: Data("%PDF-nov".utf8), calendar: calendar)
        try books.saveBankStatement(accountID: account.id, periodEnd: day(12, 31), filename: "dic.pdf",
                                    data: Data("%PDF-dic".utf8), calendar: calendar)

        let package = try books.accountantPackage(from: day(11, 1), to: day(11, 30), calendar: calendar)
        #expect(package.statements.count == 1)
        let statement = try #require(package.statements.first)
        #expect(statement.data == Data("%PDF-nov".utf8))
        #expect(statement.name.hasSuffix("2026-11.pdf"))
        #expect(statement.name.contains(account.name))

        // Borrado, ya no está.
        let document = try #require(try books.bankStatement(accountID: account.id, periodEnd: day(11, 30), calendar: calendar))
        try books.deleteBankStatement(document)
        #expect(try books.accountantPackage(from: day(11, 1), to: day(11, 30), calendar: calendar).statements.isEmpty)
    }
}
