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
        let title: String
        if PlaceFill.hasGoogleName(expense) {
            let merchant = ExpensePlaceAnnotation.merchant(in: expense.merchant)
            title = ExpensePlaceAnnotation.isUnnamed(merchant) ? expense.category : merchant
        } else {
            title = ExpensePlaceAnnotation.displayText(in: expense.merchant)
        }
        self.init(
            title: title,
            amountCents: expense.amountInCents,
            date: expense.date
        )
    }
}
