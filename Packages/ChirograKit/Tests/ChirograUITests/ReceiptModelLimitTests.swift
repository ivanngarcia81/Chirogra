import ChirograCore
import Foundation
import Testing
@testable import ChirograUI

/// El total que propone el modelo del aparato (Double) se pasa a centavos solo si es un número finito dentro del tope
/// (revisión 2 del 9-dic, arreglado en la 3): antes `Int64(...)` cerraba la app con un total de 1e20 dólares.
@Suite("Recibo con el modelo del aparato: tope de importes")
struct ReceiptModelLimitTests {
    @Test("Un total de 1e20 dólares del modelo ya no cierra la app: se descarta")
    func hugeModelTotalIsDropped() async {
        await #expect(processExitsWith: .success) {
            let fields = ReceiptModelFields(merchant: "", date: "", total: 1e20, salesTax: 1e20, category: "")
            await MainActor.run {
                let reading = fields.merged(into: ReceiptReading(), rules: ReceiptRuleResult(amounts: [Int64.max]), categories: [], now: Date())
                precondition(reading.total == nil && reading.salesTax == nil)
            }
        }
    }

    @Test("Infinito, NaN y lo que pasa del tope no son un total")
    @MainActor
    func nonFiniteModelTotalsAreDropped() {
        let rules = ReceiptRuleResult(amounts: [1_234, Money.maximumMinorUnits])
        for total in [Double.infinity, -Double.infinity, .nan, 1e11 + 0.01, 1e300] {
            let fields = ReceiptModelFields(merchant: "", date: "", total: total, salesTax: 0, category: "")
            #expect(fields.merged(into: ReceiptReading(), rules: rules, categories: [], now: Date()).total == nil, "\(total)")
        }
    }

    @Test("Un total normal, o justo en el tope, que aparece en el recibo se usa como antes")
    @MainActor
    func normalModelTotalIsKept() {
        let rules = ReceiptRuleResult(amounts: [1_234, 100, Money.maximumMinorUnits])
        let fields = ReceiptModelFields(merchant: "", date: "", total: 12.34, salesTax: 1, category: "")
        let reading = fields.merged(into: ReceiptReading(), rules: rules, categories: [], now: Date())
        #expect(reading.total == 1_234 && reading.salesTax == 100)
        let atCap = ReceiptModelFields(merchant: "", date: "", total: 100_000_000_000, salesTax: 0, category: "")
        #expect(atCap.merged(into: ReceiptReading(), rules: rules, categories: [], now: Date()).total == Money.maximumMinorUnits)
    }
}
