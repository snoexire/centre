import Foundation

// "HK$820 left · about HK$63 a day for 13 days" on the Spending card.
nonisolated struct BudgetPace: Equatable {
    // Negative when over budget.
    let leftCents: Int
    // Only for the current month: days left including today, and what
    // can be spent each of those days.
    let daysLeft: Int?
    let perDayCents: Int?

    var isOver: Bool { leftCents < 0 }

    // Share of the budget spent, 0 when there is no budget.
    let fractionSpent: Double

    init?(spentCents: Int, budgetCents: Int, month: Date, now: Date = Date(), calendar: Calendar = .current) {
        guard budgetCents > 0 else { return nil }
        leftCents = budgetCents - spentCents
        fractionSpent = Double(spentCents) / Double(budgetCents)

        if calendar.isDate(month, equalTo: now, toGranularity: .month),
           let range = calendar.range(of: .day, in: .month, for: now) {
            let today = calendar.component(.day, from: now)
            let days = range.count - today + 1
            daysLeft = days
            perDayCents = leftCents > 0 ? leftCents / days : nil
        } else {
            daysLeft = nil
            perDayCents = nil
        }
    }
}

// Whole dollars, rounded to the nearest dollar: "HK$63".
func hkdWhole(_ cents: Int) -> String {
    let dollars = (cents + (cents >= 0 ? 50 : -50)) / 100
    return Decimal(dollars).formatted(
        .currency(code: "HKD")
            .locale(Locale(identifier: "en_HK"))
            .precision(.fractionLength(0))
    )
}
