import Foundation
import Testing
@testable import Centre

@Suite("Travel and payment amounts")
@MainActor
struct CountryNameTests {
    @Test("Use the current locale for the country, and only infer unambiguous currencies")
    func country() {
        #expect(CountryName.display(code: "JP") == Locale.current.localizedString(forRegionCode: "JP"))
        if Locale.current.language.languageCode == "en" {
            #expect(CountryName.display(code: "JP") == "Japan")
        }
        #expect(CountryName.fallback(currency: "JPY") == CountryName.display(code: "JP"))
        #expect(CountryName.fallback(currency: "USD") == nil)
        #expect(CountryName.fallback(currency: "EUR") == nil)
        #expect(CountryName.fallback(currency: "HKD") == nil)
    }

    @Test("A known location wins over the currency, including HK")
    func paymentCountry() throws {
        let expense = CentreExpense(amountInCents: 0, merchant: "Bookshop", category: "Needs details",
                                    paymentMethod: "Credit card", date: .now)
        let japan = try #require(CountryName.display(code: "JP"))
        expense.originalCurrency = "JPY"
        expense.originalAmountMinor = 1200
        #expect(ExpenseRow.subtitle(for: expense).hasPrefix("Paid in \(japan)"))
        expense.latitude = 22.3
        expense.longitude = 114.1
        #expect(CountryName.paidIn(expense) == nil)
        expense.countryCode = "HK"
        #expect(CountryName.paidIn(expense) == nil)
        expense.countryCode = "JP"
        expense.category = "Shopping"
        #expect(ExpenseRow.subtitle(for: expense).hasPrefix("Paid in \(japan)"))
    }

    @Test("Cards to record shows yen for both the pending and the recorded card payment")
    func latestAmount() throws {
        let fixture = try CardApprovalFixture()
        fixture.event.parsedCurrencyCode = "JPY"
        fixture.event.parsedAmountInCents = 1200
        let waiting = PaymentSourcesView.latestPayment(waiting: fixture.event, recorded: nil)
        #expect(waiting?.amount == "¥1,200")
        #expect(waiting?.isWaiting == true)
        let expense = CentreExpense(amountInCents: 0, merchant: "Bookshop", category: "Shopping",
                                    paymentMethod: "Credit card", date: .now)
        PaymentImportService.markForeign(expense, minor: 1200, currency: "JPY")
        let recorded = PaymentSourcesView.latestPayment(waiting: nil, recorded: expense)
        #expect(recorded?.amount == "¥1,200")
        #expect(recorded?.isWaiting == false)
    }
}
