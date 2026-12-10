import Foundation

/// Documento de venta visto por el resumen de sales tax (factura o nota de crédito).
public struct SalesTaxDocument: Hashable, Sendable {
    public struct Tax: Hashable, Sendable {
        public var rateID: UUID?
        public var name: String
        public var rateMillionths: Int64
        public var taxableBase: Int64
        public var amount: Int64

        public init(rateID: UUID?, name: String, rateMillionths: Int64, taxableBase: Int64, amount: Int64) {
            self.rateID = rateID
            self.name = name
            self.rateMillionths = rateMillionths
            self.taxableBase = taxableBase
            self.amount = amount
        }
    }

    public var date: Date
    /// Ventas netas del documento (líneas menos descuento), sin impuesto. Negativo en notas de crédito.
    public var netSales: Int64
    /// Base gravable del documento. Negativa en notas de crédito.
    public var taxableBase: Int64
    /// Cliente exento: toda la venta cuenta como exenta.
    public var isExempt: Bool
    public var taxes: [Tax]

    public init(date: Date, netSales: Int64, taxableBase: Int64, isExempt: Bool, taxes: [Tax]) {
        self.date = date
        self.netSales = netSales
        self.taxableBase = taxableBase
        self.isExempt = isExempt
        self.taxes = taxes
    }
}

/// Resumen de sales tax del periodo (DISEÑO §4.7): ventas gravables, no gravables y exentas,
/// e impuesto cobrado por tasa (jurisdicción).
public struct SalesTaxSummary: Hashable, Sendable {
    public struct RateRow: Hashable, Sendable, Identifiable {
        public var name: String
        public var rateMillionths: Int64
        public var taxableSales: Int64
        public var tax: Int64
        /// Tasa configurada de la que sale la fila (para saber su agencia); `nil` en documentos antiguos.
        public var rateID: UUID? = nil
        public var id: String { "\(name)-\(rateMillionths)" }
        public var percent: Decimal { Decimal(rateMillionths) / 10_000 }
    }

    public var from: Date
    public var to: Date
    public var totalSales: Int64
    public var taxableSales: Int64
    public var exemptSales: Int64
    public var rows: [RateRow]

    /// Ventas de artículos o servicios no gravables (ni gravables ni de clientes exentos).
    // Sin desbordar, como los demás reportes (revisión del 9-dic).
    public var nonTaxableSales: Int64 { totalSales.saturatingSubtracting(taxableSales).saturatingSubtracting(exemptSales) }
    public var totalTax: Int64 { rows.reduce(Int64(0)) { $0.saturatingAdding($1.tax) } }
}

extension ReportBuilder {
    public static func salesTaxSummary(documents: [SalesTaxDocument], from: Date, to: Date) -> SalesTaxSummary {
        let inRange = documents.filter { $0.date >= from && $0.date <= to }
        var rows: [String: SalesTaxSummary.RateRow] = [:]
        var order: [String] = []
        for tax in inRange.flatMap(\.taxes) {
            let key = tax.rateID?.uuidString ?? "\(tax.name)-\(tax.rateMillionths)"
            if rows[key] == nil {
                order.append(key)
                rows[key] = SalesTaxSummary.RateRow(name: tax.name, rateMillionths: tax.rateMillionths, taxableSales: 0, tax: 0, rateID: tax.rateID)
            }
            guard var row = rows[key] else { continue }
            row.taxableSales = row.taxableSales.saturatingAdding(tax.taxableBase)
            row.tax = row.tax.saturatingAdding(tax.amount)
            rows[key] = row
        }
        return SalesTaxSummary(
            from: from, to: to,
            totalSales: inRange.reduce(Int64(0)) { $0.saturatingAdding($1.netSales) },
            taxableSales: inRange.filter { !$0.isExempt }.reduce(Int64(0)) { $0.saturatingAdding($1.taxableBase) },
            exemptSales: inRange.filter(\.isExempt).reduce(Int64(0)) { $0.saturatingAdding($1.netSales) },
            rows: stableOrder(order.compactMap { rows[$0] })
        )
    }

    /// Las líneas de impuesto de una factura son una relación de SwiftData, que no guarda orden: sin esto las filas
    /// salían en otro orden en cada arranque. Mismo criterio que `stableOrder` de las tasas (ChirograData): primero la
    /// mayor (la estatal) y, entre iguales, por nombre; si aun así empatan, en el orden en que aparecieron.
    static func stableOrder(_ rows: [SalesTaxSummary.RateRow]) -> [SalesTaxSummary.RateRow] {
        rows.enumerated().sorted { a, b in
            (b.element.rateMillionths, a.element.name.lowercased(), a.offset)
                < (a.element.rateMillionths, b.element.name.lowercased(), b.offset)
        }.map(\.element)
    }
}

/// Posición frente a la agencia según el saldo de Sales Tax Payable: se debe, está saldado o hay saldo a favor
/// (p. ej. se pagó el periodo y después una nota de crédito devolvió impuesto).
public enum SalesTaxPosition: Hashable, Sendable {
    case owed(Int64)
    case settled
    case credit(Int64)

    public init(liabilityBalance: Int64) {
        self = liabilityBalance > 0 ? .owed(liabilityBalance)
            : liabilityBalance < 0 ? .credit(Int64(0).saturatingSubtracting(liabilityBalance)) : .settled
    }

    /// Importe siempre positivo para mostrar junto a «por pagar» o «a favor».
    public var amount: Int64 {
        switch self {
        case .owed(let value), .credit(let value): value
        case .settled: 0
        }
    }
}
