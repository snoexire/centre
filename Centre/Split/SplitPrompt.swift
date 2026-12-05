import Foundation

// What a personal payment hands to a new group expense.
nonisolated struct SplitPrefill: Equatable {
    var title: String
    var amountCents: Int
    var date: Date
}

// "Split this?" for big payments: asked once per payment, only for
// recent ones, and never for a payment already split.
enum SplitPrompt {
    static let thresholdKey = "centre.split.promptThresholdCents"
    static let defaultThresholdCents = 30_000
    // Older payments are not brought up again.
    static let maximumAge: TimeInterval = 7 * 24 * 60 * 60

    // Choices in the Control panel; 0 is off.
    static let thresholdChoices = [0, 10_000, 20_000, 30_000, 50_000, 100_000]

    static func thresholdCents(defaults: UserDefaults = .standard) -> Int {
        defaults.object(forKey: thresholdKey) as? Int ?? defaultThresholdCents
    }

    static func prefill(for expense: CentreExpense) -> SplitPrefill {
        SplitPrefill(
            title: ExpensePlaceAnnotation.displayText(in: expense.merchant),
            amountCents: expense.amountInCents,
            date: expense.date
        )
    }

    // The newest payment to ask about, if any.
    static func candidate(
        in expenses: [CentreExpense],
        thresholdCents: Int,
        now: Date = Date()
    ) -> CentreExpense? {
        guard thresholdCents > 0 else { return nil }
        return expenses
            .filter {
                $0.amountInCents >= thresholdCents
                    && !$0.splitPromptHandled
                    && $0.splitExpenseID == nil
                    && $0.date <= now
                    && now.timeIntervalSince($0.date) <= maximumAge
            }
            .max { $0.date < $1.date }
    }
}
