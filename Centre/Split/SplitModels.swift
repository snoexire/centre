import Foundation

// Centre Split data model (see the Centre Split project plan).
// Rules that keep a later move to a server cheap:
// - Centre's own UUIDs everywhere, never Apple or server IDs.
// - Money is whole cents in an Int, with the currency code beside it.
// - Changes are append-only; deletes are flags so they sync.
// - Balances are never stored: they are rebuilt from the change log.
// Personal Wallet payments never enter this model.
// nonisolated: plain values and maths, usable from sync code off the main actor.

nonisolated struct SplitGroup: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var currency = "HKD"
    var createdAt = Date()
    var archived = false
    // Made for splitting with one person, so it shows under People, not
    // Groups. Nil in groups saved before this existed; see SplitLedger.isPair.
    var isPair: Bool? = nil
}

nonisolated struct SplitMember: Codable, Identifiable, Equatable {
    var id = UUID()
    var displayName: String
    // A guest has no Centre app; they can claim this member when they join.
    var isGuest: Bool
    // Filled in by sync once a Centre user claims the member.
    var participantID: String?
    // Their college or hall from setup (HomeCollege raw value), shown next
    // to the name to tell people apart. Nil for guests and outside CUHK.
    var college: String? = nil
    // Set on a guest found to be someone already in the group: everything
    // they paid or owe moves to that member.
    var mergedInto: UUID? = nil
    // Their profile photo: a small JPEG (ProfilePhoto keeps it under 24 KB).
    var photo: Data? = nil

    // Someone added by name who hasn't joined with their own Centre.
    var isOnCentre: Bool { !isGuest || participantID != nil }
}

nonisolated enum SplitType: String, Codable, CaseIterable {
    case equal, exact, percentage, shares
}

// What each included member's part is, by split type:
// equal: ignored · exact: cents · percentage: basis points (5000 = 50%)
// shares: a weight (2 : 1 : 1).
nonisolated struct SplitShare: Codable, Equatable {
    var memberID: UUID
    var value: Int
}

nonisolated struct SplitExpense: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var amountCents: Int
    var paidBy: UUID
    var splitType: SplitType
    var shares: [SplitShare]
    var date = Date()
    var note: String?
    var editedAt = Date()
    var deleted = false
    // The expense's own currency when it isn't the group's, like "JPY".
    // amountCents and exact shares are then in that currency.
    var currency: String? = nil
    // The estimate in the group's currency at that day's rate. Saved with
    // the expense so everyone sees the same number and it never changes.
    // Nil while waiting to go online; the expense then isn't in balances yet.
    var groupAmountCents: Int? = nil

    // The amount in the group's currency, if known.
    var amountInGroup: Int? { currency == nil ? amountCents : groupAmountCents }
}

// Recorded when someone settles up: `from` paid `to`.
nonisolated struct SplitPayment: Codable, Identifiable, Equatable {
    var id = UUID()
    var from: UUID
    var to: UUID
    var amountCents: Int
    var date = Date()
    var deleted = false
}

// One entry in a group's change log. Every phone syncs and replays it.
nonisolated struct SplitChange: Codable, Identifiable, Equatable {
    static let schemaVersion = 1

    enum Kind: String, Codable {
        case groupCreated, groupRenamed, groupArchived
        case memberAdded, memberClaimed, memberMerged, memberRenamed, memberPhoto
        case expenseAdded, expenseEdited, expenseDeleted
        case paymentRecorded, paymentDeleted
    }

    var id = UUID()
    var groupID: UUID
    // Kept as text so an older app can skip kinds it doesn't know.
    var kind: String
    var authorMemberID: UUID?
    var createdAt = Date()
    var schemaVersion = SplitChange.schemaVersion

    var group: SplitGroup?
    var member: SplitMember?
    var expense: SplitExpense?
    var payment: SplitPayment?

    var knownKind: Kind? { Kind(rawValue: kind) }

    init(
        groupID: UUID,
        kind: Kind,
        author: UUID? = nil,
        at date: Date = Date(),
        group: SplitGroup? = nil,
        member: SplitMember? = nil,
        expense: SplitExpense? = nil,
        payment: SplitPayment? = nil
    ) {
        self.groupID = groupID
        self.kind = kind.rawValue
        self.authorMemberID = author
        self.createdAt = date
        self.group = group
        self.member = member
        self.expense = expense
        self.payment = payment
    }
}
