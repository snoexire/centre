import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("Payments in other currencies")
@MainActor
struct ForeignCurrencyTests {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("A yen amount is read in yen, not dropped",
          arguments: [("¥1,200", 1200), ("JPY 1,200", 1200), ("JP¥980", 980), ("￥ 3400", 3400)])
    func yen(_ text: String, _ expected: Int) {
        let parsed = CardNotificationParser.parseForeignAmount(text)
        #expect(parsed?.code == "JPY")
        #expect(parsed?.minor == expected)
    }

    @Test("Currencies with cents keep them")
    func cents() {
        #expect(CardNotificationParser.parseForeignAmount("US$12.50")?.minor == 1250)
        #expect(CardNotificationParser.parseForeignAmount("€ 9.80")?.code == "EUR")
    }

    @Test("Junk and Hong Kong dollars are not foreign amounts",
          arguments: ["", "¥", "HK$12.00", "HKD 12.00", "¥12.345", "ABC 12", "¥-5", "$12.00"])
    func notForeign(_ text: String) {
        #expect(CardNotificationParser.parseForeignAmount(text) == nil)
    }

    @Test("A Suica-style card notification becomes a yen payment")
    func suicaNotification() throws {
        let payment = try #require(CardNotificationParser.parse(
            title: "Suica", subtitle: "Tokyo Metro", body: "¥210", date: date, paymentMethod: "Other"
        ))
        #expect(payment.currencyCode == "JPY")
        #expect(payment.amountInCents == 210)
        #expect(payment.merchant == "Tokyo Metro")
    }

    @Test("HK$ card payments still parse as before")
    func hkdUnchanged() throws {
        let payment = try #require(CardNotificationParser.parse(
            title: "HSBC Red", subtitle: "Maxim's", body: "HK$38.00", date: date, paymentMethod: "Other"
        ))
        #expect(payment.currencyCode == "HKD")
        #expect(payment.amountInCents == 3800)
    }

    @Test("A foreign expense waits for its rate with HK$ at zero, then shows yen")
    func waitsForRate() {
        let expense = CentreExpense(amountInCents: 999, merchant: "Tokyo Metro", category: "Transport",
                                    paymentMethod: "Other", date: date)
        PaymentImportService.markForeign(expense, minor: 21000, currency: "JPY")
        #expect(expense.isWaitingForRate)
        #expect(expense.amountInCents == 0)
        #expect(expense.originalAmountText == "¥21,000")
    }

    @Test("HK$ payments are left alone")
    func hkdNotMarked() {
        let expense = CentreExpense(amountInCents: 3800, merchant: "Maxim's", category: "Food",
                                    paymentMethod: "Other", date: date)
        PaymentImportService.markForeign(expense, minor: 3800, currency: "HKD")
        #expect(!expense.isForeign)
        #expect(expense.amountInCents == 3800)
        #expect(expense.originalAmountText == nil)
    }

    @Test("Converting yen to HK$ uses the rate")
    func conversion() {
        // 21,000 yen at 0.0523 HK$ per yen = HK$1,098.30
        #expect(Money.convert(21000, from: "JPY", to: "HKD", rate: Decimal(string: "0.0523")!) == 109830)
    }

    @Test("The amount field keeps only numbers",
          arguments: [("12a.5b", 2, "12.5"), ("1,5", 2, "1.5"), ("1.234", 2, "1.23"),
                      ("12.59", 0, "12"), ("..5", 2, ".5"), ("abc", 2, "")])
    func amountFilter(_ input: String, _ decimals: Int, _ expected: String) {
        #expect(ExpenseEditor.cleanAmount(input, decimals: decimals) == expected)
    }
}
