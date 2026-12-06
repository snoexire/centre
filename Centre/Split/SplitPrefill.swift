import Foundation

// What a personal payment hands to a new group expense.
nonisolated struct SplitPrefill: Equatable {
    var title: String
    var amountCents: Int
    var date: Date
}

extension SplitPrefill {
    // The short place name, amount and date of a payment.
    init(expense: CentreExpense) {
        self.init(
            title: ExpensePlaceAnnotation.displayText(in: expense.merchant),
            amountCents: expense.amountInCents,
            date: expense.date
        )
    }
}
