import Foundation

// A group's current state, rebuilt by replaying its change log.
// Conflict rules: each expense is its own record; the edit with the
// later editedAt wins, and a delete beats an earlier edit.
nonisolated struct SplitLedger: Equatable {
    var group: SplitGroup?
    var members: [UUID: SplitMember] = [:]
    var expenses: [UUID: SplitExpense] = [:]
    var payments: [UUID: SplitPayment] = [:]

    init(changes: [SplitChange]) {
        let ordered = changes.sorted {
            $0.createdAt != $1.createdAt
                ? $0.createdAt < $1.createdAt
                : $0.id.uuidString < $1.id.uuidString
        }
        for change in ordered {
            apply(change)
        }
    }

    private mutating func apply(_ change: SplitChange) {
        // Kinds from a newer Centre are skipped, not guessed at.
        guard let kind = change.knownKind else { return }

        switch kind {
        case .groupCreated, .groupRenamed, .groupArchived:
            // A change can only describe the group it belongs to.
            if let group = change.group, group.id == change.groupID { self.group = group }

        case .memberAdded, .memberClaimed:
            if let member = change.member { members[member.id] = member }

        case .expenseAdded, .expenseEdited, .expenseDeleted:
            guard let incoming = change.expense else { return }
            if let current = expenses[incoming.id] {
                if current.deleted && !incoming.deleted && incoming.editedAt <= current.editedAt { return }
                if incoming.editedAt < current.editedAt && !incoming.deleted { return }
            }
            expenses[incoming.id] = incoming

        case .paymentRecorded, .paymentDeleted:
            if let payment = change.payment { payments[payment.id] = payment }
        }
    }

    // Just you and one other person. Groups saved before isPair existed
    // count when they have two members and are named after the other one.
    // A third person makes it a group.
    func isPair(me: UUID?) -> Bool {
        guard let group, members.count == 2 else { return false }
        if let isPair = group.isPair { return isPair }
        let key = group.name.trimmingCharacters(in: .whitespaces).lowercased()
        return other(than: me).map { $0.displayName.trimmingCharacters(in: .whitespaces).lowercased() == key } ?? false
    }

    // The other person, in a group of two.
    func other(than me: UUID?) -> SplitMember? {
        members.values.first { $0.id != me }
    }

    var activeExpenses: [SplitExpense] {
        expenses.values.filter { !$0.deleted }.sorted { $0.date > $1.date }
    }

    var activePayments: [SplitPayment] {
        payments.values.filter { !$0.deleted }.sorted { $0.date > $1.date }
    }

    var balances: [UUID: Int] {
        SplitEngine.balances(
            members: Array(members.keys),
            expenses: Array(expenses.values),
            payments: Array(payments.values)
        )
    }
}
