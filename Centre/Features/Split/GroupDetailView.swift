import SwiftUI

// One group: where everyone stands, who pays whom, and the expenses.
struct GroupDetailView: View {
    let groupID: UUID

    @Environment(SplitStore.self)
    private var store

    @Environment(\.dismiss)
    private var dismiss

    @State private var editing: SplitExpense?
    @State private var addingExpense = false
    @State private var addingFriend = false
    @State private var friendName = ""
    @State private var settling: SplitEngine.Transfer?

    var body: some View {
        if let ledger = store.groups[groupID], let group = ledger.group {
            content(ledger, group: group)
        } else {
            ContentUnavailableView("Group not found", systemImage: "person.2.slash")
        }
    }

    private func content(_ ledger: SplitLedger, group: SplitGroup) -> some View {
        let me = store.me(in: groupID)
        let balances = ledger.balances
        let transfers = SplitEngine.simplify(balances)
        func name(_ id: UUID) -> String {
            id == me ? "You" : ledger.members[id]?.displayName ?? "Someone"
        }

        return List {
            Section {
                HStack {
                    Text("Your balance").font(.headline)
                    Spacer()
                    BalanceText(cents: me.flatMap { balances[$0] } ?? 0)
                }
                ForEach(ledger.members.values.sorted { $0.displayName < $1.displayName }) { member in
                    if member.id != me {
                        LabeledContent(member.displayName) {
                            let cents = balances[member.id] ?? 0
                            Text(cents == 0 ? "Settled" : (cents > 0 ? "gets back " : "owes ") + hkd(abs(cents)))
                                .monospacedDigit()
                        }
                    }
                }
            }

            if !transfers.isEmpty {
                Section {
                    ForEach(Array(transfers.enumerated()), id: \.offset) { _, transfer in
                        HStack {
                            Text("\(name(transfer.from)) → \(name(transfer.to))")
                            Spacer()
                            Text(hkd(transfer.amountCents)).monospacedDigit()
                            if transfer.to == me {
                                ShareLink(item: SplitStore.reminder(
                                    to: name(transfer.from),
                                    amountCents: transfer.amountCents,
                                    group: group.name
                                )) {
                                    Image(systemName: "bell")
                                }
                                .accessibilityLabel("Remind \(name(transfer.from))")
                            }
                            Button("Paid") { settling = transfer }
                        }
                        .buttonStyle(.borderless)
                    }
                } header: {
                    Text("Settle up")
                } footer: {
                    Text("The fewest payments that settle everyone. Nobody pays more than they owe.")
                }
            }

            Section("Expenses") {
                Button("Add Expense", systemImage: "plus.circle.fill") { addingExpense = true }
                ForEach(ledger.activeExpenses) { expense in
                    Button { editing = expense } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(expense.title).foregroundStyle(.primary)
                                Text("\(name(expense.paidBy)) paid · \(expense.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(hkd(expense.amountCents)).monospacedDigit().foregroundStyle(.primary)
                        }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { store.delete(expense, in: groupID) }
                    }
                }
                ForEach(ledger.activePayments) { payment in
                    LabeledContent("\(name(payment.from)) paid \(name(payment.to))") {
                        Text(hkd(payment.amountCents)).monospacedDigit()
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(group.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis.circle") {
                    Button("Add friend", systemImage: "person.badge.plus") { addingFriend = true }
                    Button("Archive group", systemImage: "archivebox", role: .destructive) {
                        store.archive(groupID)
                        dismiss()
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add Expense", systemImage: "plus") { addingExpense = true }
            }
        }
        .sheet(isPresented: $addingExpense) {
            NavigationStack { AddSplitExpenseView(groupID: groupID) }
        }
        .sheet(item: $editing) { expense in
            NavigationStack { AddSplitExpenseView(groupID: groupID, editing: expense) }
        }
        .alert("Add friend", isPresented: $addingFriend) {
            TextField("Name", text: $friendName)
            Button("Add") {
                let trimmed = friendName.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { store.addGuest(named: trimmed, to: groupID) }
                friendName = ""
            }
            Button("Cancel", role: .cancel) { friendName = "" }
        }
        .confirmationDialog("Record payment?", isPresented: Binding(
            get: { settling != nil }, set: { if !$0 { settling = nil } }
        ), presenting: settling) { transfer in
            Button("\(name(transfer.from)) paid \(name(transfer.to)) \(hkd(transfer.amountCents))") {
                store.recordPayment(from: transfer.from, to: transfer.to,
                                    amountCents: transfer.amountCents, in: groupID)
            }
        }
    }
}
