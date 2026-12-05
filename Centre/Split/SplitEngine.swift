import Foundation

// Plain Swift split maths with no CloudKit or UI code, so it can be
// unit-tested now and ported to a server or Android later.
nonisolated enum SplitEngine {
    enum SplitError: Error, Equatable {
        case nobodyIncluded
        case amountNotPositive
        case exactDoesNotAddUp(expected: Int, actual: Int)
        case percentagesDoNotAddUp(actualBasisPoints: Int)
        case invalidShare
    }

    // How much each included member owes for one expense, in cents.
    // Leftover cents go one each to members sorted by ID, so every
    // phone gets exactly the same answer.
    static func owed(by expense: SplitExpense) throws -> [UUID: Int] {
        let amount = expense.amountCents
        let shares = expense.shares.sorted { $0.memberID.uuidString < $1.memberID.uuidString }
        guard amount > 0 else { throw SplitError.amountNotPositive }
        guard !shares.isEmpty else { throw SplitError.nobodyIncluded }

        switch expense.splitType {
        case .equal:
            return distribute(amount, weights: shares.map { ($0.memberID, 1) })

        case .exact:
            guard shares.allSatisfy({ $0.value >= 0 }) else { throw SplitError.invalidShare }
            let total = shares.reduce(0) { $0 + $1.value }
            guard total == amount else {
                throw SplitError.exactDoesNotAddUp(expected: amount, actual: total)
            }
            return Dictionary(uniqueKeysWithValues: shares.map { ($0.memberID, $0.value) })

        case .percentage:
            guard shares.allSatisfy({ $0.value >= 0 }) else { throw SplitError.invalidShare }
            let total = shares.reduce(0) { $0 + $1.value }
            guard total == 10_000 else {
                throw SplitError.percentagesDoNotAddUp(actualBasisPoints: total)
            }
            return distribute(amount, weights: shares.map { ($0.memberID, $0.value) })

        case .shares:
            guard shares.allSatisfy({ $0.value > 0 }) else { throw SplitError.invalidShare }
            return distribute(amount, weights: shares.map { ($0.memberID, $0.value) })
        }
    }

    // What each member owes in the group's currency. Parts of a foreign
    // expense are scaled to its saved estimate, so they add up to it
    // exactly. Nil while the estimate is missing.
    static func owedInGroup(by expense: SplitExpense) throws -> [UUID: Int]? {
        let owed = try owed(by: expense)
        guard expense.currency != nil else { return owed }
        guard let total = expense.groupAmountCents, total > 0 else { return nil }
        let weights = owed.sorted { $0.key.uuidString < $1.key.uuidString }.map { ($0.key, $0.value) }
        return distribute(total, weights: weights)
    }

    // Each member's part rounded down, then the leftover cents in order.
    private static func distribute(_ amount: Int, weights: [(UUID, Int)]) -> [UUID: Int] {
        let totalWeight = weights.reduce(0) { $0 + $1.1 }
        var parts = weights.map { ($0.0, amount * $0.1 / totalWeight) }
        var leftover = amount - parts.reduce(0) { $0 + $1.1 }
        var index = 0
        while leftover > 0 {
            if weights[index].1 > 0 {
                parts[index].1 += 1
                leftover -= 1
            }
            index = (index + 1) % parts.count
        }
        return Dictionary(uniqueKeysWithValues: parts)
    }

    // Positive: the group owes this member. Negative: they owe the group.
    // Paying back raises the payer's balance and lowers the receiver's.
    // All balances in a group add up to zero.
    static func balances(
        members: [UUID],
        expenses: [SplitExpense],
        payments: [SplitPayment]
    ) -> [UUID: Int] {
        var balance = Dictionary(uniqueKeysWithValues: members.map { ($0, 0) })
        for expense in expenses where !expense.deleted {
            guard let owed = try? owedInGroup(by: expense), let paid = expense.amountInGroup else { continue }
            balance[expense.paidBy, default: 0] += paid
            for (member, cents) in owed {
                balance[member, default: 0] -= cents
            }
        }
        for payment in payments where !payment.deleted {
            balance[payment.from, default: 0] += payment.amountCents
            balance[payment.to, default: 0] -= payment.amountCents
        }
        return balance
    }

    struct Transfer: Equatable {
        let from: UUID
        let to: UUID
        let amountCents: Int
    }

    // Who should pay whom. Simplified: largest debtor pays largest
    // creditor, repeat; at most n − 1 payments for n people. Not simplified:
    // each debtor pays the people they owe from the original expenses.
    static func simplify(_ balances: [UUID: Int]) -> [Transfer] {
        func ordered(_ list: [(UUID, Int)]) -> [(UUID, Int)] {
            list.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.uuidString < $1.0.uuidString }
        }
        var creditors = ordered(balances.filter { $0.value > 0 }.map { ($0.key, $0.value) })
        var debtors = ordered(balances.filter { $0.value < 0 }.map { ($0.key, -$0.value) })
        var transfers: [Transfer] = []

        while let creditor = creditors.first, let debtor = debtors.first {
            let amount = min(creditor.1, debtor.1)
            transfers.append(Transfer(from: debtor.0, to: creditor.0, amountCents: amount))
            creditors[0].1 -= amount
            debtors[0].1 -= amount
            creditors = ordered(creditors.filter { $0.1 > 0 })
            debtors = ordered(debtors.filter { $0.1 > 0 })
        }
        return transfers
    }
}
