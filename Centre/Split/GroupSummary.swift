import Foundation

// What the group page shows from your side. Pure maths, so it is tested.
nonisolated struct GroupSummary {
    enum Involvement: Equatable {
        case lent(Int)
        case borrowed(Int)
        case notInvolved
    }

    // A balance between you and one other person, or between two others.
    struct Pair: Equatable {
        let other: UUID
        // Positive: they owe you. Negative: you owe them.
        let cents: Int
    }

    let me: UUID
    let ledger: SplitLedger

    var myNet: Int { ledger.balances[me] ?? 0 }

    var spentTogether: Int {
        ledger.activeExpenses.reduce(0) { $0 + ($1.amountInGroup ?? 0) }
    }

    var myShare: Int {
        ledger.activeExpenses.reduce(0) { total, expense in
            total + (((try? SplitEngine.owedInGroup(by: expense)) ?? nil)?[me] ?? 0)
        }
    }

    var transfers: [SplitEngine.Transfer] { SplitEngine.simplify(ledger.balances) }

    // What you owe or are owed by each person, from the settle-up plan.
    func pair(with other: UUID) -> Int {
        transfers.reduce(0) { total, transfer in
            if transfer.from == other && transfer.to == me { return total + transfer.amountCents }
            if transfer.from == me && transfer.to == other { return total - transfer.amountCents }
            return total
        }
    }

    // "you lent HK$660", "you borrowed HK$40" or "not involved".
    func involvement(in expense: SplitExpense) -> Involvement {
        guard let owed = (try? SplitEngine.owedInGroup(by: expense)) ?? nil,
              let total = expense.amountInGroup else { return .notInvolved }
        let myPart = owed[me] ?? 0
        if expense.paidBy == me {
            let lent = total - myPart
            return lent > 0 ? .lent(lent) : .notInvolved
        }
        return myPart > 0 ? .borrowed(myPart) : .notInvolved
    }
}
