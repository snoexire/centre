import Foundation
import Testing
@testable import Centre

@Suite("Currencies")
struct CurrencyTests {
    @Test("Amounts in currencies with and without decimals")
    func minorUnits() {
        #expect(Money.minorUnits(from: "3,400", currency: "JPY") == 3_400)
        #expect(Money.minorUnits(from: "3400.5", currency: "JPY") == nil)
        #expect(Money.minorUnits(from: "12.5", currency: "HKD") == 1_250)
        #expect(Money.minorUnits(from: "12.345", currency: "HKD") == nil)
        #expect(Money.minorUnits(from: "0", currency: "HKD") == nil)
        #expect(Money.editableText(3_400, "JPY") == "3400")
        #expect(Money.editableText(1_250, "HKD") == "12.5")
    }

    @Test("Formatting and converting at a saved rate")
    func formatAndConvert() {
        #expect(Money.format(3_400, "JPY") == "¥3,400")
        #expect(Money.format(17_000, "HKD") == "HK$170.00")
        #expect(Money.convert(3_400, from: "JPY", to: "HKD", rate: Decimal(string: "0.05")!) == 17_000)
        #expect(Money.convert(1_000, from: "HKD", to: "JPY", rate: 20) == 200)
    }

    @Test("A foreign expense counts at its saved estimate, split to add up exactly")
    func foreignExpense() throws {
        let (a, b, c) = (UUID(), UUID(), UUID())
        var expense = SplitExpense(title: "Taxi", amountCents: 3_400, paidBy: a, splitType: .equal,
                                   shares: [a, b, c].map { SplitShare(memberID: $0, value: 1) })
        expense.currency = "JPY"
        #expect(try SplitEngine.owedInGroup(by: expense) == nil)
        #expect(SplitEngine.balances(members: [a, b, c], expenses: [expense], payments: []).values.allSatisfy { $0 == 0 })

        expense.groupAmountCents = 17_000
        let owed = try #require(try SplitEngine.owedInGroup(by: expense))
        #expect(owed.values.reduce(0, +) == 17_000)
        let balances = SplitEngine.balances(members: [a, b, c], expenses: [expense], payments: [])
        #expect(balances[a] == 17_000 - owed[a]!)
        #expect(balances.values.reduce(0, +) == 0)
    }
}
