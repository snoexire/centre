import Foundation

// Spending counts only your part of a payment you split with a group: you
// paid HK$120 for four people, your share is HK$30, so HK$30 is spent. The
// rest is owed back to you, shown separately. Before you choose how to split
// it (and for guests' groups that can't be read), the whole payment counts.
nonisolated enum BudgetShare {
    // `amountCents` is the payment in HK$; the share is a fraction of the
    // group expense, so it works even when the group uses another currency.
    static func counted(amountCents: Int, myShareCents: Int, totalCents: Int) -> Int {
        guard totalCents > 0, myShareCents >= 0, myShareCents <= totalCents else { return amountCents }
        if myShareCents == totalCents { return amountCents }
        var result = Decimal(amountCents) * Decimal(myShareCents) / Decimal(totalCents)
        var copy = result
        NSDecimalRound(&result, &copy, 0, .plain)
        return NSDecimalNumber(decimal: result).intValue
    }
}

extension CentreExpense {
    var isTopUp: Bool { category == TopUpMerchants.category }

    // What this payment adds to the budget and monthly totals.
    @MainActor
    func countedCents(_ store: SplitStore) -> Int {
        if isTopUp { return 0 }
        guard let split = SplitSummary(expense: self, store: store) else { return amountInCents }
        return BudgetShare.counted(amountCents: amountInCents, myShareCents: split.myShareCents, totalCents: split.totalCents)
    }
}
