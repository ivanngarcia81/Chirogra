import Foundation
import Testing
@testable import ChirograCore

/// Leer un CSV en una sola pasada (revisión 2, rendimiento): con «Omitir las filas que no se lean» da lo mismo que la
/// lectura de antes, que volvía a escribir y a leer el archivo por cada fila mala (`LecturaDeAntes`, copiada tal cual),
/// y 5.000 filas con 500 malas se leen en segundos, no en minutos.
@Suite("CSV: una sola pasada")
struct CSVUnaPasadaTests {
    /// La lectura de antes del arreglo: un `DateFormatter` por fila y, para saltar las filas malas, volver a escribir el
    /// archivo sin la mala y leerlo otra vez desde el principio.
    enum LecturaDeAntes {
        static func parse(_ text: String, settings: CSVImportSettings, calendar: Calendar) throws -> [BankStatementLine] {
            let mapping = settings.mapping
            guard mapping.amount != nil || (mapping.debit != nil || mapping.credit != nil) else { throw BankStatementError.missingColumn("amount") }
            var lines: [BankStatementLine] = []
            for (index, row) in CSVBankSource.rows(text, delimiter: settings.delimiter).enumerated() {
                if index == 0, settings.hasHeaderRow { continue }
                if row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
                func cell(_ column: Int?) -> String {
                    guard let column, row.indices.contains(column) else { return "" }
                    return row[column].trimmingCharacters(in: .whitespacesAndNewlines)
                }
                guard let day = CSVBankSource.parseDate(cell(mapping.date), format: settings.dateFormat, calendar: calendar) else {
                    throw BankStatementError.unreadableRow(index + 1)
                }
                var amount: Int64
                if mapping.amount != nil {
                    guard let value = BankAmountParser.minorUnits(cell(mapping.amount)) else { throw BankStatementError.unreadableRow(index + 1) }
                    amount = value
                } else {
                    let out = cell(mapping.debit).isEmpty ? 0 : BankAmountParser.minorUnits(cell(mapping.debit))
                    let into = cell(mapping.credit).isEmpty ? 0 : BankAmountParser.minorUnits(cell(mapping.credit))
                    guard let out, let into else { throw BankStatementError.unreadableRow(index + 1) }
                    amount = into.magnitude == 0 ? -Int64(out.magnitude) : Int64(into.magnitude) - Int64(out.magnitude)
                }
                if settings.amountSign == .inverted, mapping.amount != nil { amount = -amount }
                lines.append(BankStatementLine(date: day, amount: amount, details: cell(mapping.details), payee: cell(mapping.payee),
                                               memo: cell(mapping.memo), checkNumber: cell(mapping.checkNumber),
                                               externalID: cell(mapping.reference).isEmpty ? "" : "ref:" + cell(mapping.reference)))
            }
            guard !lines.isEmpty else { throw BankStatementError.empty }
            return BankStatementLine.assigningStableIDs(lines, calendar: calendar)
        }

        static func parse(_ text: String, settings: CSVImportSettings, skippingUnreadable: Bool,
                          calendar: Calendar) throws -> (lines: [BankStatementLine], skipped: [Int]) {
            guard skippingUnreadable else { return (try parse(text, settings: settings, calendar: calendar), []) }
            var current = CSVBankSource.rows(text, delimiter: settings.delimiter)
            var original = current.indices.map { $0 + 1 }
            var skipped: [Int] = []
            while true {
                do {
                    return (try parse(serialize(current, delimiter: settings.delimiter), settings: settings, calendar: calendar), skipped.sorted())
                } catch BankStatementError.unreadableRow(let row) where current.indices.contains(row - 1) {
                    skipped.append(original[row - 1])
                    current.remove(at: row - 1)
                    original.remove(at: row - 1)
                }
            }
        }

        static func serialize(_ rows: [[String]], delimiter: Character) -> String {
            rows.map { row in
                row.map { field in
                    guard field.contains(delimiter) || field.contains("\"") || field.contains("\n") || field.contains("\r") else { return field }
                    return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
                }
                .joined(separator: String(delimiter))
            }
            .joined(separator: "\n")
        }
    }

    let calendar = Calendar(identifier: .gregorian)

    /// Lo mismo (movimientos y filas omitidas) o el mismo error, con y sin «Omitir».
    func expectSame(_ text: String, _ settings: CSVImportSettings, sourceLocation: SourceLocation = #_sourceLocation) {
        for skipping in [false, true] {
            let before = Result { try LecturaDeAntes.parse(text, settings: settings, skippingUnreadable: skipping, calendar: calendar) }
            let now = Result {
                try CSVBankSource(text: text, settings: settings, calendar: calendar).parse(skippingUnreadable: skipping)
            }
            switch (before, now) {
            case (.success(let a), .success(let b)):
                #expect(a.lines == b.lines, sourceLocation: sourceLocation)
                #expect(a.skipped == b.skipped, sourceLocation: sourceLocation)
            case (.failure(let a), .failure(let b)):
                #expect(a as? BankStatementError == b as? BankStatementError, sourceLocation: sourceLocation)
            default:
                Issue.record("Distinto con «Omitir» = \(skipping): antes \(before), ahora \(now)", sourceLocation: sourceLocation)
            }
        }
        // Sin «Omitir», `parse()` sigue igual que antes.
        let plain = Result { try CSVBankSource(text: text, settings: settings, calendar: calendar).parse() }
        let old = Result { try LecturaDeAntes.parse(text, settings: settings, calendar: calendar) }
        switch (old, plain) {
        case (.success(let a), .success(let b)): #expect(a == b, sourceLocation: sourceLocation)
        case (.failure(let a), .failure(let b)): #expect(a as? BankStatementError == b as? BankStatementError, sourceLocation: sourceLocation)
        default: Issue.record("parse() distinto: antes \(old), ahora \(plain)", sourceLocation: sourceLocation)
        }
    }

    @Test("Da lo mismo que la lectura de antes: cabecera, comillas, filas vacías, cargos y abonos, signo, referencias")
    func sameAsBefore() throws {
        let signed = CSVImportSettings(mapping: CSVColumnMapping(date: 0, details: 1, amount: 2))
        let text = #"""
        Date,Description,Amount
        10/01/2026,"UBER, TRIP",-18.40
        10/02/2026,MAL,abc
        13/40/2026,FECHA MALA,-1.00

        10/03/2026,"CAFÉ ""LA ESQUINA""",-5.25
        10/03/2026,"CAFÉ ""LA ESQUINA""",-5.25
        10/04/2026,"VARIAS
        LÍNEAS",1800.00
        ,,
        10/05/2026,SIN IMPORTE,
        10/06/2026,DEPÓSITO,(12.00)
        """#
        expectSame(text, signed)
        expectSame("\u{FEFF}" + text, signed)
        // Con fin de línea de Windows (\r\n), la lectura de antes perdía un campo entre comillas con un salto de línea
        // dentro: al volver a escribir el archivo no lo ponía entre comillas y omitía el depósito de 1.800 como ilegible.
        // Ahora sale lo mismo que con \n; sin ese campo, lo mismo que antes.
        let windows = text.replacingOccurrences(of: "\n", with: "\r\n")
        let fromWindows = try CSVBankSource(text: windows, settings: signed, calendar: calendar).parse(skippingUnreadable: true)
        let fromUnix = try CSVBankSource(text: text, settings: signed, calendar: calendar).parse(skippingUnreadable: true)
        #expect(fromWindows.skipped == fromUnix.skipped)
        #expect(fromWindows.lines.map(\.amount) == fromUnix.lines.map(\.amount) && fromWindows.lines.contains { $0.amount == 180_000 })
        #expect(fromWindows.lines.map(\.externalID) == fromUnix.lines.map(\.externalID))
        expectSame(windows.replacingOccurrences(of: "\"VARIAS\r\nLÍNEAS\"", with: "VARIAS"), signed)
        var noHeader = signed
        noHeader.hasHeaderRow = false
        expectSame(text, noHeader)          // la cabecera es una fila mala más (la 1)
        var inverted = signed
        inverted.amountSign = .inverted
        expectSame(text, inverted)

        let twoColumns = CSVImportSettings(mapping: CSVColumnMapping(date: 0, details: 1, debit: 2, credit: 3, payee: 4, memo: 5,
                                                                     reference: 6, checkNumber: 7),
                                           dateFormat: "yyyy-MM-dd", delimiter: ";")
        let semicolons = #"""
        Fecha;Concepto;Cargo;Abono;Beneficiario;Nota;Ref;Cheque
        2026-10-01;Renta;1200.00;;Casero;octubre;R-1;101
        2026-10-02;Malo;x;;;;R-2;
        2026-10-03;Depósito;;500.00;;;R-3;
        01/10/2026;Fecha de otro formato;1.00;;;;R-4;
        2026-10-04;Devolución;-3.00;;;;;
        2026-10-05;"Con ; dentro";2.00;;;;R-6;
        """#
        expectSame(semicolons, twoColumns)
        // Todas malas: el mismo error (vacío) con y sin omitir; sin columna de importe, el mismo error.
        expectSame("Date,Description,Amount\nx,a,1\ny,b,2\n", signed)
        expectSame("Date,Description,Amount\n10/01/2026,a,1\n", CSVImportSettings(mapping: CSVColumnMapping(date: 0, details: 1)))
        expectSame("", signed)
    }

    @Test("Da lo mismo que la lectura de antes en un archivo generado con una fila mala de cada ocho")
    func sameAsBeforeGenerated() throws {
        var text = "Posted Date,Description,Amount,Reference\n"
        for i in 0..<400 {
            let day = String(format: "%02d", i % 28 + 1)
            switch i % 8 {
            case 0: text += "10/\(day)/2026,MAL \(i),uno,\n"
            case 3: text += "2026-10-02,FECHA \(i),-1.00,\n"
            case 5: text += "10/\(day)/2026,\"Pago, \(i)\",-\(i % 500).25,REF\(i % 7)\n"
            case 6: text += "\n"
            default: text += "10/\(day)/2026,Pago \(i % 13),\(i % 2 == 0 ? "" : "-")\(i % 90).10,\n"
            }
        }
        let settings = try #require(CSVImportSettings.suggested(for: text))
        expectSame(text, settings)
        let result = try CSVBankSource(text: text, settings: settings, calendar: calendar).parse(skippingUnreadable: true)
        #expect(result.skipped.count == 100)
    }

    @Test("5.000 filas con 500 malas: en segundos (antes, unos 5 minutos)")
    func fiveThousandRows() throws {
        var text = "Date,Description,Amount\n"
        for i in 0..<5_000 {
            text += i % 10 == 0 ? "2026-10-02,MAL \(i),-1.00\n" : "10/\(String(format: "%02d", i % 28 + 1))/2026,Pago \(i),-\(i % 500).25\n"
        }
        let settings = try #require(CSVImportSettings.suggested(for: text))
        let clock = ContinuousClock()
        var result: (lines: [BankStatementLine], skipped: [Int]) = ([], [])
        let elapsed = try clock.measure {
            result = try CSVBankSource(text: text, settings: settings, calendar: calendar).parse(skippingUnreadable: true)
        }
        #expect(result.lines.count == 4_500)
        #expect(result.skipped.count == 500 && result.skipped.first == 2 && result.skipped.last == 4_992)
        // Margen amplio (Debug y una máquina ocupada): la lectura de antes pasaba de los 5 minutos.
        #expect(elapsed < .seconds(30))
    }
}
