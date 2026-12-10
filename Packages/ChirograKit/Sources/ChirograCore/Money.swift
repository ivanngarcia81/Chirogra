import Foundation

/// Código de moneda ISO 4217 con el número de decimales de su unidad mínima.
public struct CurrencyCode: Hashable, Sendable, Codable {
    public let code: String
    public let minorUnitDigits: Int

    public init(code: String, minorUnitDigits: Int = 2) {
        self.code = code
        self.minorUnitDigits = minorUnitDigits
    }

    public static let usd = CurrencyCode(code: "USD")

    /// 10^minorUnitDigits (100 para USD).
    public var minorUnitsPerMajor: Int64 {
        var value: Int64 = 1
        for _ in 0..<minorUnitDigits { value *= 10 }
        return value
    }
}

/// Importe exacto en unidades mínimas (centavos). Nunca se usa `Double` para dinero.
public struct Money: Hashable, Sendable, Codable, Comparable {
    public var minorUnits: Int64
    public var currency: CurrencyCode

    public init(minorUnits: Int64, currency: CurrencyCode = .usd) {
        self.minorUnits = minorUnits
        self.currency = currency
    }

    /// Convierte un `Decimal` (p. ej. lo que escribe el usuario) redondeando a la unidad mínima, mitad hacia arriba. Lo
    /// que pasa del tope (`maximumMinorUnits`) se queda justo por encima de él, con su signo: antes, un número enorme
    /// salía convertido en otro cualquiera sin aviso; así lo rechaza quien mira el tope (revisión del 9-dic).
    /// `NaN` no es un importe: sale también justo por encima del tope (en positivo), siempre igual; antes daba un número
    /// distinto en cada ejecución.
    public init(decimal: Decimal, currency: CurrencyCode = .usd) {
        var scaled = decimal * Decimal(currency.minorUnitsPerMajor)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        let beyond = Self.maximumMinorUnits + 1
        if rounded.isNaN || rounded > Decimal(beyond) {
            self.init(minorUnits: beyond, currency: currency)
        } else if rounded < Decimal(-beyond) {
            self.init(minorUnits: -beyond, currency: currency)
        } else {
            self.init(minorUnits: NSDecimalNumber(decimal: rounded).int64Value, currency: currency)
        }
    }

    /// El importe más grande que acepta la app en un campo, un archivo del banco o una línea de un asiento:
    /// $100,000,000,000.00 (cien mil millones: holgado sobre las facturas de $50 mil millones con impuesto que ya se
    /// prueban). Con él, las sumas no pueden desbordar (harían falta cientos de miles de líneas al tope), y un número
    /// absurdo (una columna equivocada del CSV, varios ceros de más) no entra en los libros.
    public static let maximumMinorUnits: Int64 = 10_000_000_000_000

    /// `true` si el importe (con cualquier signo) no pasa del tope.
    public static func isWithinLimit(_ minorUnits: Int64) -> Bool {
        minorUnits.magnitude <= UInt64(maximumMinorUnits)
    }

    /// El importe recortado a ±(tope + 1), con su signo. Para **leer** lo que ya está guardado (de la 1.4, de iCloud o de
    /// una copia vieja) sin que las sumas desborden y cierren la app: los importes normales no cambian, y uno imposible
    /// se queda justo por encima del tope, así que se sigue viendo que no es válido (revisión del 9-dic).
    @inlinable
    public static func clampedToLimit(_ minorUnits: Int64) -> Int64 {
        let beyond = maximumMinorUnits + 1
        return Swift.min(Swift.max(minorUnits, -beyond), beyond)
    }

    public static func zero(_ currency: CurrencyCode = .usd) -> Money {
        Money(minorUnits: 0, currency: currency)
    }

    public var decimalValue: Decimal {
        Decimal(minorUnits) / Decimal(currency.minorUnitsPerMajor)
    }

    public func formatted(locale: Locale = .current) -> String {
        decimalValue.formatted(.currency(code: currency.code).locale(locale))
    }

    public static func + (lhs: Money, rhs: Money) -> Money {
        precondition(lhs.currency == rhs.currency, "No se pueden sumar monedas distintas")
        return Money(minorUnits: lhs.minorUnits + rhs.minorUnits, currency: lhs.currency)
    }

    public static func - (lhs: Money, rhs: Money) -> Money {
        precondition(lhs.currency == rhs.currency, "No se pueden restar monedas distintas")
        return Money(minorUnits: lhs.minorUnits - rhs.minorUnits, currency: lhs.currency)
    }

    public static prefix func - (value: Money) -> Money {
        Money(minorUnits: -value.minorUnits, currency: value.currency)
    }

    public static func < (lhs: Money, rhs: Money) -> Bool {
        precondition(lhs.currency == rhs.currency, "No se pueden comparar monedas distintas")
        return lhs.minorUnits < rhs.minorUnits
    }
}

extension Int64 {
    /// Suma que se queda en el máximo (o el mínimo) en vez de desbordar y cerrar la app.
    @inlinable
    public func saturatingAdding(_ other: Int64) -> Int64 {
        let (sum, overflow) = addingReportingOverflow(other)
        guard overflow else { return sum }
        return other > 0 ? .max : .min
    }

    /// Resta que se queda en el máximo (o el mínimo) en vez de desbordar y cerrar la app.
    @inlinable
    public func saturatingSubtracting(_ other: Int64) -> Int64 {
        let (difference, overflow) = subtractingReportingOverflow(other)
        guard overflow else { return difference }
        return other < 0 ? .max : .min
    }

    /// División entera redondeando la mitad lejos de cero (convención contable habitual).
    @inlinable
    public func dividedRoundingHalfAwayFromZero(by divisor: Int64) -> Int64 {
        precondition(divisor > 0, "El divisor debe ser positivo")
        let quotient = self / divisor
        let remainder = self % divisor
        if Swift.abs(remainder) * 2 >= divisor {
            return self >= 0 ? quotient + 1 : quotient - 1
        }
        return quotient
    }

    /// `self × factor ÷ divisor`, redondeando la mitad lejos de cero, con la multiplicación en 128 bits. La de 64 bits
    /// (`(a * b).dividedRoundingHalfAwayFromZero(by:)`) cerraba la app con importes grandes: una factura de $100 millones
    /// con $10 millones de descuento desbordaba `descuento × subtotal` (auditoría del 23-nov). Mismo resultado que
    /// la fórmula de antes siempre que esa no desborde.
    @inlinable
    public func multiplied(by factor: Int64, dividedRoundingHalfAwayFromZeroBy divisor: Int64) -> Int64 {
        precondition(divisor > 0, "El divisor debe ser positivo")
        let (quotient, remainder) = divisor.dividingFullWidth(multipliedFullWidth(by: factor))
        guard remainder.magnitude >= divisor.magnitude - remainder.magnitude else { return quotient }
        return (self < 0) != (factor < 0) ? quotient - 1 : quotient + 1
    }

    /// Lo mismo que `multiplied(by:dividedRoundingHalfAwayFromZeroBy:)`, pero si el resultado pasa de ±`limit` se queda
    /// en ±`limit` en vez de cerrar la app (`dividingFullWidth` se detiene si el cociente no cabe en 64 bits). Para
    /// multiplicar por un porcentaje que elige el usuario: copiar un presupuesto con +400 % una y otra vez lo hacía
    /// crecer sin fin hasta cerrar la app hacia la novena copia (revisión del 9-dic).
    @inlinable
    public func multiplied(by factor: Int64, dividedRoundingHalfAwayFromZeroBy divisor: Int64, clampingTo limit: Int64) -> Int64 {
        precondition(divisor > 0 && limit >= 0, "El divisor debe ser positivo y el límite no negativo")
        let negative = (self < 0) != (factor < 0)
        let product = magnitude.multipliedFullWidth(by: factor.magnitude)
        let divisor = UInt64(divisor)
        // Con la parte alta ≥ divisor el cociente no cabe ni en 64 bits sin signo: seguro que pasa del límite.
        guard product.high < divisor else { return negative ? -limit : limit }
        let (quotient, remainder) = divisor.dividingFullWidth(product)
        guard quotient < UInt64(limit) else { return negative ? -limit : limit }
        let rounded = remainder >= divisor - remainder ? quotient + 1 : quotient
        return negative ? -Int64(rounded) : Int64(rounded)
    }
}
