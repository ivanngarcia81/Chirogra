import ChirograCore
import ChirograData
import Foundation
import Testing
@testable import ChirograUI

/// Logos de los comercios (1.5, canvas «6 · Logos de los comercios»): qué icono sale sin logo, el nombre que se enseña,
/// el texto del banco debajo y de qué direcciones se baja un logo.
@MainActor
@Suite("Logos de los comercios")
struct MerchantLogoTests {
    func movement(_ details: String, payee: String = "", memo: String = "", source: BankSourceKind = .plaid,
                  logo: String = "", category: String = "", check: String = "") -> BankTransaction {
        let transaction = BankTransaction(accountID: nil, date: .now, amount: -1_462, details: details, externalID: "x", source: source)
        transaction.payee = payee
        transaction.memo = memo
        transaction.merchantLogoURL = logo
        transaction.merchantCategory = category
        transaction.checkNumber = check
        return transaction
    }

    @Test("Sin logo: la categoría de Plaid agrupada, el cheque, el eslabón o la hoja")
    func glyphs() {
        #expect(MerchantGlyph(movement("TACOS EL GÜERO", category: "FOOD_AND_DRINK")) == .food)
        #expect(MerchantGlyph(movement("THE HOME DEPOT", category: "HOME_IMPROVEMENT")) == .shop)
        #expect(MerchantGlyph(movement("ZELLE TO MARIA LOPEZ", category: "TRANSFER_OUT")) == .transfer)
        #expect(MerchantGlyph(movement("MONTHLY SERVICE FEE", category: "BANK_FEES")) == .fee)
        #expect(MerchantGlyph(movement("SQUARE INC", category: "INCOME")) == .income)
        // El cheque gana a la categoría; sin categoría (o una que no conocemos), el eslabón; de un archivo, la hoja.
        #expect(MerchantGlyph(movement("CHECK 1043", category: "TRANSFER_OUT", check: "1043")) == .check)
        #expect(MerchantGlyph(movement("DEBIT CARD PURCHASE 4471")) == .bank)
        #expect(MerchantGlyph(movement("ALGO", category: "OTHER")) == .bank)
        #expect(MerchantGlyph(movement("POS 8812 FERRET LA LLAVE", source: .ofx, category: "FOOD_AND_DRINK", check: "12")) == .file)
        #expect(MerchantGlyph.allCases.allSatisfy { !$0.title.isEmpty })
    }

    @Test("El nombre del comercio como título y el texto del banco debajo, solo si es otro")
    func titles() {
        let wendys = movement("Wendy's", payee: "Wendy's", memo: "WENDY'S #1042", category: "FOOD_AND_DRINK")
        #expect(wendys.shownTitle == "Wendy's")
        #expect(wendys.bankText == "WENDY'S #1042")
        #expect(wendys.plaidCategoryTitle == MerchantGlyph.food.title)

        let zelle = movement("ZELLE TO MARIA LOPEZ")
        #expect(zelle.shownTitle == "ZELLE TO MARIA LOPEZ")
        #expect(zelle.bankText == nil)
        #expect(zelle.plaidCategoryTitle == nil)

        // De un archivo: la descripción del banco aunque traiga beneficiario (OFX `NAME`).
        let file = movement("POS 8812 FERRET", payee: "FERRET", source: .ofx)
        #expect(file.shownTitle == "POS 8812 FERRET")
        #expect(file.bankText == nil)
        #expect(movement("", payee: "Renta", source: .csv).shownTitle == "Renta")
        // Mismo texto con otras mayúsculas: no se repite.
        #expect(movement("Shell", payee: "Shell", memo: "SHELL").bankText == nil)
    }

    @Test("Los logos solo se bajan de los servidores de Plaid por https")
    func allowedLogos() {
        #expect(MerchantLogoStore.allowedURL("https://plaid-merchant-logos.plaid.com/wendys_1042.png") != nil)
        #expect(MerchantLogoStore.allowedURL("https://plaid.com/logo.png") != nil)
        #expect(MerchantLogoStore.allowedURL("http://plaid-merchant-logos.plaid.com/a.png") == nil)
        #expect(MerchantLogoStore.allowedURL("https://evil.example.com/plaid.com.png") == nil)
        #expect(MerchantLogoStore.allowedURL("https://plaid.com.evil.example/a.png") == nil)
        #expect(MerchantLogoStore.allowedURL("https://notplaid.com/a.png") == nil)
        #expect(MerchantLogoStore.allowedURL("") == nil)
        #expect(movement("Shell", logo: "https://plaid-merchant-logos.plaid.com/shell.png").merchantLogo != nil)
    }
}
