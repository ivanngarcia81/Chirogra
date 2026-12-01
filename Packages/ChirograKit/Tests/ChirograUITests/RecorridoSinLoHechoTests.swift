import Testing
@testable import ChirograUI

/// El recorrido corto de Ventas y Gastos no repite lo que la persona acaba de hacer en «Aprende haciendo» (pedido del
/// usuario del 30-nov).
@MainActor @Suite("Recorrido corto sin lo ya hecho")
struct RecorridoSinLoHechoTests {
    private func titulos(_ id: RecorridoID, _ hechos: Set<String>) -> [String] {
        Recorrido.sinLoHecho(id.pasos(aFondo: false), hechos: hechos).map(\.titulo)
    }

    @Test("Sin «Aprende haciendo», Ventas y Gastos enseñan el botón +")
    func sinGuiado() {
        #expect(titulos(.sales, []).contains("Crea una factura"))
        #expect(titulos(.expenses, []).contains("Anota un gasto"))
        #expect(titulos(.padSales, []).contains("Crea una factura"))
        #expect(titulos(.padExpenses, []).contains("Anota un gasto"))
    }

    @Test("Con la factura emitida y el gasto guardado, esos pasos se saltan y los demás siguen")
    func conGuiado() {
        let hechos: Set = ["factura.emitida", "gasto.guardado"]
        for id in [RecorridoID.sales, .padSales] {
            #expect(!titulos(id, hechos).contains("Crea una factura"))
            #expect(titulos(id, hechos).count == id.pasos(aFondo: false).count - 1)
        }
        for id in [RecorridoID.expenses, .padExpenses] {
            #expect(!titulos(id, hechos).contains("Anota un gasto"))
            #expect(titulos(id, hechos).count == id.pasos(aFondo: false).count - 1)
        }
    }

    @Test("Solo la factura: Gastos sigue enseñando su botón")
    func soloFactura() {
        #expect(!titulos(.sales, ["factura.emitida"]).contains("Crea una factura"))
        #expect(titulos(.expenses, ["factura.emitida"]).contains("Anota un gasto"))
    }

    @Test("Los eventos que se recuerdan son los que espera «Aprende haciendo»")
    func eventos() {
        let esperados = Set(RecorridoID.guiado.pasos(aFondo: false).compactMap { paso -> String? in
            if case .evento(let evento) = paso.espera { evento } else { nil }
        })
        #expect(Recorrido.eventosQueSeRecuerdan.isSubset(of: esperados))
        let usados = Set(RecorridoID.allCases.flatMap { $0.pasos(aFondo: false) }.compactMap(\.hechoEnGuiado))
        #expect(usados == Recorrido.eventosQueSeRecuerdan)
    }
}
