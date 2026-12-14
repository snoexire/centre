import Foundation
import SwiftData
import SwiftUI

// One group: who's in it, where you stand, who pays whom, and the
// expenses by day. Money always has words with its colour.
struct GroupDetailView: View {
    let groupID: UUID

    @Environment(SplitStore.self)
    var store

    @Environment(SplitSync.self)
    private var sync

    @Environment(\.dismiss)
    private var dismiss

    @State var editing: SplitExpense?
    // A waiting payment (PendingSplitSection) whose split you're setting.
    @State private var settingSplit: CentreExpense?
    @Environment(\.modelContext)
    private var modelContext
    @State private var addingExpense = false
    @State private var addingPeople = false
    @State private var renaming = false
    @State private var newName = ""
    @State var settling: SplitEngine.Transfer?
    @State var paidAmount = ""
    @State var renamingMember: SplitMember?
    @State var memberName = ""
    @State private var confirmingLeave = false
    @State private var notSettled = false
    @State var inviting = false
    @State var copiedCode = false
    @State var pickingGuestFor: UUID?
    // A guest, and who in the group they turned out to be.
    @State var merging: (guest: SplitMember, into: SplitMember)?

    var body: some View {
        if let ledger = store.groups[groupID], let group = ledger.group, let me = store.me(in: groupID) {
            content(ledger, group: group, summary: GroupSummary(me: me, ledger: ledger))
        } else if store.groups[groupID]?.group != nil {
            // Joined; you're added as soon as the group has loaded.
            ProgressView("Joining…")
        } else {
            ContentUnavailableView("Group not found", systemImage: "person.2.slash")
        }
    }

    func name(_ id: UUID, in ledger: SplitLedger, me: UUID) -> String {
        id == me ? "You" : firstName(ledger.members[id]?.displayName ?? "Someone")
    }

    func firstName(_ name: String) -> String {
        String(name.split(separator: " ").first ?? Substring(name))
    }

    // You first, then everyone else by name.
    func orderedMembers(_ ledger: SplitLedger, me: UUID) -> [SplitMember] {
        ledger.members.values.sorted {
            ($0.id == me ? 0 : 1, $0.displayName) < ($1.id == me ? 0 : 1, $1.displayName)
        }
    }

    private func content(_ ledger: SplitLedger, group: SplitGroup, summary: GroupSummary) -> some View {
        let me = summary.me
        let others = orderedMembers(ledger, me: me).filter { $0.id != me }
        let guests = store.linkCandidates(except: groupID)
        let transfers = summary.transfers

        return List {
            summarySection(ledger, group: group, summary: summary, me: me)

            PendingSplitSection(groupID: groupID, setting: $settingSplit)

            balancesSection(others, guests: guests, ledger: ledger, summary: summary)
            settleSection(transfers, ledger: ledger, group: group, me: me)
            expensesSection(ledger, summary: summary)

            Section {
                inviteCard
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(12)
        .navigationLinkIndicatorVisibility(.hidden)
        .navigationDestination(item: $pickingGuestFor) { memberID in
            if let target = store.linkTarget(memberID, in: groupID) {
                GuestLinkPicker(target: target)
            } else {
                ContentUnavailableView("Member unavailable", systemImage: "person.slash")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    Button(store.cloud[groupID]?.joinCode == nil ? "Invite with link or code" : "Show invite",
                           systemImage: "link") { inviting = true }
                    Button("Add people", systemImage: "person.badge.plus") { addingPeople = true }
                    if !ledger.isPair(me: me) {
                        Button("Rename group", systemImage: "pencil") {
                            newName = group.name
                            renaming = true
                        }
                    }
                    Divider()
                    Button(ledger.isPair(me: me) ? "Delete split" : "Leave group",
                           systemImage: ledger.isPair(me: me) ? "trash" : "rectangle.portrait.and.arrow.right",
                           role: .destructive) {
                        if summary.myNet == 0 { confirmingLeave = true } else { notSettled = true }
                    }
                }
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add expense", systemImage: "plus") { addingExpense = true }
                    .buttonStyle(.glassProminent)
            }
        }
        .sheet(isPresented: $addingExpense) {
            NavigationStack { AddSplitExpenseView(groupID: groupID) }
        }
        .sheet(item: $settingSplit) { payment in
            NavigationStack {
                AddSplitExpenseView(
                    groupID: groupID,
                    prefill: SplitPrefill(expense: payment),
                    onSaved: { saved in
                        PendingSplitSection.finish(payment, saved: saved, context: modelContext)
                        settingSplit = nil
                    }
                )
            }
        }
        .sheet(item: $editing) { expense in
            NavigationStack { AddSplitExpenseView(groupID: groupID, editing: expense) }
        }
        .task { await sync.keepFresh() }
        .sheet(isPresented: $inviting) {
            NavigationStack { InviteView(groupID: groupID) }
        }
        .sheet(isPresented: $addingPeople) {
            NavigationStack { AddPeopleView(groupID: groupID) }
        }
        .alert("Rename group", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") { store.rename(groupID, to: newName) }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            ledger.isPair(me: me)
                ? "Delete your split with \(ledger.other(than: me).map { firstName($0.displayName) } ?? group.name)?"
                : "Leave \(group.name)?",
            isPresented: $confirmingLeave
        ) {
            Button("Cancel", role: .cancel) {}
            Button(ledger.isPair(me: me) ? "Delete split" : "Leave group", role: .destructive) {
                store.leave(groupID)
                dismiss()
            }
        } message: {
            Text(ledger.isPair(me: me)
                 ? "You're settled up. It's removed from your list on this iPhone."
                 : "You're settled up, so you can leave. The group carries on for everyone else.")
        }
        .alert("Settle up first", isPresented: $notSettled) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(summary.myNet > 0
                 ? "You're owed \(hkd(summary.myNet)). Once it's settled you can \(ledger.isPair(me: me) ? "delete this split" : "leave")."
                 : "You owe \(hkd(-summary.myNet)). Once it's settled you can \(ledger.isPair(me: me) ? "delete this split" : "leave").")
        }
        // How much was paid: the whole amount, or part of it.
        .alert("Rename", isPresented: Binding(
            get: { renamingMember != nil }, set: { if !$0 { renamingMember = nil } }
        ), presenting: renamingMember) { member in
            TextField("Name", text: $memberName)
            Button("Save") { store.rename(member: member.id, to: memberName, in: groupID) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Everyone in the group sees the new name.")
        }
        .alert("Mark as paid", isPresented: Binding(
            get: { settling != nil }, set: { if !$0 { settling = nil } }
        ), presenting: settling) { transfer in
            TextField("Amount", text: $paidAmount)
                .keyboardType(.decimalPad)
            Button("Save") {
                if let cents = Self.paidCents(paidAmount, owed: transfer.amountCents) {
                    store.recordPayment(from: transfer.from, to: transfer.to, amountCents: cents, in: groupID)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { transfer in
            Text("How much did \(name(transfer.from, in: ledger, me: me).lowercasedIfYou) pay \(name(transfer.to, in: ledger, me: me).lowercasedIfYou)? The full amount is \(hkd(transfer.amountCents)).")
        }
    }

    // A typed payment, up to what's owed. Nil if it isn't an amount.
    static func paidCents(_ typed: String, owed: Int) -> Int? {
        guard let cents = ExpenseEditingSession.amountInCents(from: typed), cents <= owed else { return nil }
        return cents
    }
}

extension String {
    // "You paid you" never appears; "Greg paid You" reads "Greg paid you".
    var lowercasedIfYou: String { self == "You" ? "you" : self }
}
