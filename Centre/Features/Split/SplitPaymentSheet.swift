import SwiftUI
import SwiftData

// Swipe → Split: the payment at the top, then who it's split with, a
// group or one person. Picking one opens Add expense filled in from the
// payment (name, amount, date, you paid). The payment itself stays in your
// spending and is never shared.
//
// With several payments (Select → Split, or a bundle), picking a group or
// person puts them all there, greyed out and not counted, until you
// choose how each is split (PendingSplitSection).
struct SplitPaymentSheet: View {
    let expenses: [CentreExpense]
    // Shown on the waiting payments: "Added from Transactions".
    var source = "Transactions"
    var onDone: () -> Void = {}
    // Splitting a whole bundle links it to the group, so payments added
    // to it later go there too.
    var linking: CentreBundle?

    init(expense: CentreExpense, onDone: @escaping () -> Void = {}) {
        self.expenses = [expense]
        self.onDone = onDone
    }

    init(
        expenses: [CentreExpense], source: String = "Transactions", linking: CentreBundle? = nil,
        onDone: @escaping () -> Void = {}
    ) {
        self.expenses = expenses
        self.source = source
        self.linking = linking
        self.onDone = onDone
    }

    // A payment already waiting in a group goes straight to its split.
    private var waitingGroup: UUID? {
        guard !isMany, expense.isWaitingForSplit, let text = expense.splitGroupID,
              let id = UUID(uuidString: text), store.groups[id] != nil else { return nil }
        return id
    }

    var expense: CentreExpense { expenses[0] }
    var isMany: Bool { expenses.count > 1 }

    @Environment(SplitStore.self)
    var store

    @Environment(\.modelContext)
    private var context

    @Environment(\.dismiss)
    var dismiss

    @Environment(\.accessibilityReduceMotion)
    var reduceMotion

    @AppStorage(SplitStore.myNameKey)
    private var myName = ""

    enum Mode: Hashable { case group, person }

    @State var mode = Mode.group
    @State var creatingGroup = false
    @State private var path: [UUID] = []
    // A group of just you and one person, made for this split. Put away
    // again if you go back without saving.
    @State private var newPairGroup: UUID?
    // Set after saving when people in the split aren't on Centre.
    @State private var letKnow: LetKnow?

    struct LetKnow {
        let groupID: UUID
        let title: String
        let groupName: String?
        let people: [LetThemKnowView.Person]
    }

    // The group expense made from this payment, if it still exists.
    private var linked: (groupID: UUID, expense: SplitExpense)? {
        guard !isMany, let groupText = expense.splitGroupID,
              let expenseText = expense.splitExpenseID,
              let groupID = UUID(uuidString: groupText),
              let expenseID = UUID(uuidString: expenseText),
              let shared = store.groups[groupID]?.expenses[expenseID],
              !shared.deleted else {
            return nil
        }
        return (groupID, shared)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let letKnow {
                    LetThemKnowView(
                        title: letKnow.title,
                        groupName: letKnow.groupName,
                        people: letKnow.people,
                        groupID: letKnow.groupID,
                        onDone: { dismiss() }
                    )
                } else if let linked {
                    AddSplitExpenseView(
                        groupID: linked.groupID,
                        editing: linked.expense,
                        onSaved: { _ in dismiss() }
                    )
                } else if let waitingGroup {
                    AddSplitExpenseView(
                        groupID: waitingGroup,
                        prefill: SplitPrefill(expense: expense),
                        onSaved: { saved in link(saved, groupID: waitingGroup) }
                    )
                } else {
                    chooser
                }
            }
            .navigationDestination(for: UUID.self) { groupID in
                AddSplitExpenseView(
                    groupID: groupID,
                    prefill: SplitPrefill(expense: expense),
                    onSaved: { saved in link(saved, groupID: groupID) }
                )
            }
        }
        .onChange(of: path) {
            guard path.isEmpty, let groupID = newPairGroup else { return }
            newPairGroup = nil
            if store.groups[groupID]?.activeExpenses.isEmpty == true {
                store.archive(groupID)
            }
        }
        .sheet(isPresented: $creatingGroup) {
            NavigationStack {
                NewGroupView(onCreated: { open($0) })
            }
        }
    }

    // MARK: Actions

    // Splitting with one person uses the two of you's own group, made the
    // first time and shared with them if they're on Centre. A split with
    // them from before they were on Centre is shared with them now.
    func splitWith(_ friend: SplitFriend) {
        if let existing = store.pairGroup(with: friend) {
            if let id = friend.participantID,
               let other = store.groups[existing]?.other(than: store.me(in: existing)) {
                store.link(other.id, to: id, in: existing)
            }
            open(existing)
            return
        }
        let groupID = store.createGroup(
            name: friend.name,
            myName: myName.trimmingCharacters(in: .whitespaces).isEmpty ? "Me" : myName,
            guests: friend.isOnCentre ? [] : [friend.name],
            friends: friend.isOnCentre ? [friend] : [],
            pair: true
        )
        if !isMany { newPairGroup = groupID }
        open(groupID)
    }

    // One payment: fill in Add expense. Several: put them all in now.
    func open(_ groupID: UUID) {
        linking?.splitGroupID = groupID.uuidString
        if isMany {
            splitAll(into: groupID)
        } else {
            path.append(groupID)
        }
    }

    // The payments wait in the group, on this phone only, until you choose
    // how each is split. Nothing is shared or counted yet. Payments already
    // split or waiting somewhere are left alone.
    private func splitAll(into groupID: UUID) {
        for payment in expenses where payment.splitGroupID == nil {
            payment.splitGroupID = groupID.uuidString
            payment.splitExpenseID = nil
            payment.splitSource = source
        }
        try? context.save()
        onDone()
        dismiss()
    }

    private func link(_ saved: SplitExpense, groupID: UUID) {
        expense.splitGroupID = groupID.uuidString
        expense.splitExpenseID = saved.id.uuidString
        expense.splitSource = nil
        try? context.save()
        onDone()
        if let next = Self.letKnow(about: saved, groupID: groupID, in: store) {
            path = []
            letKnow = next
        } else {
            dismiss()
        }
    }

    // People in the split who aren't on Centre, with what each owes you.
    static func letKnow(about saved: SplitExpense, groupID: UUID, in store: SplitStore) -> LetKnow? {
        guard let ledger = store.groups[groupID], let me = store.me(in: groupID) else { return nil }
        let owed = ((try? SplitEngine.owedInGroup(by: saved)) ?? nil) ?? [:]
        let people = ledger.members.values
            .filter { member in
                member.id != me && !member.isOnCentre && saved.shares.contains { $0.memberID == member.id }
            }
            .sorted { $0.displayName < $1.displayName }
            .map { member in
                LetThemKnowView.Person(id: member.id, name: member.displayName,
                                       owesCents: saved.paidBy == me ? (owed[member.id] ?? 0) : 0)
            }
        guard !people.isEmpty else { return nil }
        return LetKnow(groupID: groupID, title: saved.title, groupName: saved.title, people: people)
    }

    // MARK: Helpers

    static func recentGroups(in store: SplitStore) -> [SplitLedger] {
        store.sortedRealGroups.sorted { $0.lastUsed > $1.lastUsed }
    }

    // "Hotpot King · Today 20:14"
    static func whenText(place: String, date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        let day: String
        if calendar.isDate(date, inSameDayAs: now) {
            day = "Today"
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
                  calendar.isDate(date, inSameDayAs: yesterday) {
            day = "Yesterday"
        } else {
            day = date.formatted(.dateTime.day().month(.abbreviated))
        }
        return "\(place) · \(day) \(time)"
    }
}

// Your share and what's owed back, for a payment that was split.
struct SplitSummary {
    let groupName: String
    let myShareCents: Int
    let owedBackCents: Int
    let totalCents: Int

    @MainActor
    init?(expense: CentreExpense, store: SplitStore) {
        guard let groupText = expense.splitGroupID,
              let expenseText = expense.splitExpenseID,
              let groupID = UUID(uuidString: groupText),
              let expenseID = UUID(uuidString: expenseText),
              let ledger = store.groups[groupID],
              let shared = ledger.expenses[expenseID],
              !shared.deleted,
              let me = store.me(in: groupID),
              let owed = (try? SplitEngine.owedInGroup(by: shared)) ?? nil,
              let total = shared.amountInGroup else {
            return nil
        }
        groupName = ledger.group?.name ?? "Group"
        myShareCents = owed[me] ?? 0
        totalCents = total
        owedBackCents = shared.paidBy == me ? total - myShareCents : 0
    }
}
