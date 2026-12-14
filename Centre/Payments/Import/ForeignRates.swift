import Foundation
import SwiftData

// Payments in another currency are saved straight away, in that currency.
// This fills in their HK$ estimate (the day's rate) once the phone can reach
// the rate service, so a trip abroad never loses a payment. Only currency
// codes and the date are sent; never amounts or merchants.
enum ForeignRates {
    @MainActor
    static func fillWaiting(context: ModelContext) async {
        let descriptor = FetchDescriptor<CentreExpense>(
            predicate: #Predicate { $0.originalCurrency != nil && $0.rateToHKD == nil }
        )
        guard let waiting = try? context.fetch(descriptor), !waiting.isEmpty else { return }
        for expense in waiting {
            guard let code = expense.originalCurrency, code != "HKD",
                  let minor = expense.originalAmountMinor else { continue }
            guard let rate = try? await ExchangeRates.shared.rate(from: code, to: "HKD", on: expense.date)
            else { continue }
            expense.rateToHKD = NSDecimalNumber(decimal: rate).doubleValue
            expense.amountInCents = Money.convert(minor, from: code, to: "HKD", rate: rate)
        }
        try? context.save()
    }
}
