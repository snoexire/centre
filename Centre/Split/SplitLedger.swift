import Foundation

nonisolated enum ProfilePhotoLimit {
    static let bytes = 24 * 1024
}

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
        applyMerges()
    }

    // Guest → the member they turned out to be.
    private var merges: [UUID: UUID] = [:]

    private mutating func apply(_ change: SplitChange) {
        // Kinds from a newer Centre are skipped, not guessed at.
        guard let kind = change.knownKind else { return }

        switch kind {
        case .groupCreated, .groupRenamed, .groupArchived:
            // A change can only describe the group it belongs to.
            if let group = change.group, group.id == change.groupID { self.group = group }

        case .memberAdded, .memberClaimed:
            if let member = change.member, merges[member.id] == nil { members[member.id] = member }

        case .memberRenamed:
            // Only the name changes; everything else about the member stays.
            guard let renamed = change.member, var member = members[renamed.id] else { return }
            let name = renamed.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            member.displayName = String(name.prefix(40))
            members[renamed.id] = member

        case .memberPhoto:
            // Only the photo changes, and only a small one is taken.
            guard let updated = change.member, var member = members[updated.id],
                  (updated.photo?.count ?? 0) <= ProfilePhotoLimit.bytes else { return }
            member.photo = updated.photo
            members[updated.id] = member

        case .memberMerged:
            // Only a guest can be merged, into someone else in the group.
            guard let member = change.member, let target = member.mergedInto, target != member.id,
                  let guest = members[member.id], guest.isGuest, guest.participantID == nil,
                  members[target] != nil else { return }
            merges[member.id] = target
            members[member.id] = nil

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

    // Moves a merged guest's expenses and payments to the person they are.
    private mutating func applyMerges() {
        guard !merges.isEmpty else { return }
        let merges = self.merges
        func resolve(_ id: UUID) -> UUID {
            var id = id
            var seen: Set<UUID> = []
            while let next = merges[id], seen.insert(id).inserted { id = next }
            return id
        }
        expenses = expenses.mapValues { expense in
            var expense = expense
            expense.paidBy = resolve(expense.paidBy)
            var shares: [SplitShare] = []
            for share in expense.shares {
                let memberID = resolve(share.memberID)
                if let index = shares.firstIndex(where: { $0.memberID == memberID }) {
                    // Both were in it: one equal share, or the two parts added.
                    if expense.splitType != .equal { shares[index].value += share.value }
                } else {
                    shares.append(SplitShare(memberID: memberID, value: share.value))
                }
            }
            expense.shares = shares
            return expense
        }
        payments = payments.compactMapValues { payment in
            var payment = payment
            payment.from = resolve(payment.from)
            payment.to = resolve(payment.to)
            return payment.from == payment.to ? nil : payment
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
