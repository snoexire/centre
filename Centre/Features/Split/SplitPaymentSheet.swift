import SwiftUI
import SwiftData

// "Split this": pick a group, then a group expense is filled in from the
// payment (amount, name, date, you paid, split equally). The payment
// itself stays in your spending and is never shared.
struct SplitPaymentSheet: View {
    let expense: CentreExpense

    @Environment(SplitStore.self)
    private var store

    @Environment(\.modelContext)
    private var context

    @Environment(\.dismiss)
    private var dismiss

    @State private var creatingGroup = false
    @State private var path: [UUID] = []

    // The group expense made from this payment, if it still exists.
    private var linked: (groupID: UUID, expense: SplitExpense)? {
        guard let groupText = expense.splitGroupID,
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
                if let linked {
                    AddSplitExpenseView(
                        groupID: linked.groupID,
                        editing: linked.expense,
                        onSaved: { _ in dismiss() }
                    )
                } else {
                    groupList
                }
            }
            .navigationDestination(for: UUID.self) { groupID in
                AddSplitExpenseView(
                    groupID: groupID,
                    prefill: SplitPrompt.prefill(for: expense),
                    onSaved: { saved in link(saved, groupID: groupID) }
                )
            }
        }
        .sheet(isPresented: $creatingGroup) {
            NavigationStack { NewGroupView() }
        }
    }

    private var groupList: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ExpensePlaceAnnotation.displayText(in: expense.merchant))
                        .font(.headline)
                    Text(hkd(expense.amountInCents))
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                }
                .padding(.vertical, 4)
            } footer: {
                Text("Only the name, amount and date go into the group. Your payment stays private.")
            }

            Section("Split with") {
                ForEach(store.sortedGroups, id: \.group?.id) { ledger in
                    if let group = ledger.group {
                        NavigationLink(value: group.id) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.name)
                                Text("\(ledger.members.count) people")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Button("New Group", systemImage: "plus.circle.fill") {
                    creatingGroup = true
                }
            }
        }
        .navigationTitle("Split this")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
        }
    }

    private func link(_ saved: SplitExpense, groupID: UUID) {
        expense.splitGroupID = groupID.uuidString
        expense.splitExpenseID = saved.id.uuidString
        expense.splitPromptHandled = true
        try? context.save()
        dismiss()
    }
}

// Your share and what's owed back, for a payment that was split.
struct SplitSummary {
    let groupName: String
    let myShareCents: Int
    let owedBackCents: Int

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
        owedBackCents = shared.paidBy == me ? total - myShareCents : 0
    }
}
