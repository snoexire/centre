import Foundation
import SwiftData
import SwiftUI
import UIKit

// One group: who's in it, where you stand, who pays whom, and the
// expenses by day. Money always has words with its colour.
struct GroupDetailView: View {
    let groupID: UUID

    @Environment(SplitStore.self)
    private var store

    @Environment(SplitSync.self)
    private var sync

    @Environment(\.dismiss)
    private var dismiss

    @State private var editing: SplitExpense?
    // A waiting payment (PendingSplitSection) whose split you're setting.
    @State private var settingSplit: CentreExpense?
    @Environment(\.modelContext)
    private var modelContext
    @State private var addingExpense = false
    @State private var addingPeople = false
    @State private var renaming = false
    @State private var newName = ""
    @State private var settling: SplitEngine.Transfer?
    @State private var paidAmount = ""
    @State private var renamingMember: SplitMember?
    @State private var memberName = ""
    @State private var confirmingLeave = false
    @State private var notSettled = false
    @State private var inviting = false
    @State private var copiedCode = false
    @State private var pickingGuestFor: UUID?
    // A guest, and who in the group they turned out to be.
    @State private var merging: (guest: SplitMember, into: SplitMember)?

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

    private func name(_ id: UUID, in ledger: SplitLedger, me: UUID) -> String {
        id == me ? "You" : firstName(ledger.members[id]?.displayName ?? "Someone")
    }

    private func firstName(_ name: String) -> String {
        String(name.split(separator: " ").first ?? Substring(name))
    }

    // You first, then everyone else by name.
    private func orderedMembers(_ ledger: SplitLedger, me: UUID) -> [SplitMember] {
        ledger.members.values.sorted {
            ($0.id == me ? 0 : 1, $0.displayName) < ($1.id == me ? 0 : 1, $1.displayName)
        }
    }

    // The group's code with Copy code / Share link once it's been shared;
    // before that, one button that shares it.
    @ViewBuilder
    private var inviteCard: some View {
        let info = store.cloud[groupID]
        if let code = info?.joinCode, let url = info?.shareURL {
            VStack(alignment: .leading, spacing: 12) {
                Text("Invite with code")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(code)
                    .font(.title2.bold().monospaced())
                    .textSelection(.enabled)
                HStack(spacing: 10) {
                    Button(copiedCode ? "Copied" : "Copy code",
                           systemImage: copiedCode ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = code
                        copiedCode = true
                    }
                    .buttonStyle(.centreSmallSecondary)
                    ShareLink(item: url) {
                        Label("Share link", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.centreSmall)
                }
            }
            .padding(.vertical, 6)
        } else {
            Button("Invite with a link or code", systemImage: "person.2.badge.plus") { inviting = true }
        }
    }

    private func content(_ ledger: SplitLedger, group: SplitGroup, summary: GroupSummary) -> some View {
        let me = summary.me
        let others = orderedMembers(ledger, me: me).filter { $0.id != me }
        let guests = store.linkCandidates(except: groupID)
        let transfers = summary.transfers

        return List {
            Section {
                header(ledger, group: group, me: me)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                netCard(summary, place: ledger.isPair(me: me)
                        ? "With \(firstName(ledger.other(than: me)?.displayName ?? group.name))" : "In this group")
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            PendingSplitSection(groupID: groupID, setting: $settingSplit)

            if !others.isEmpty {
                heading("Balances")
                Section {
                    ForEach(others) { member in
                        let target = store.linkTarget(member.id, in: groupID)
                        VStack(alignment: .leading, spacing: 12) {
                            balanceRow(member, summary: summary, ledger: ledger, target: target)
                            if let target, let guest = GuestLinkCandidate.bestMatch(
                                for: member.displayName, participantID: target.participantID,
                                in: guests, dismissed: store.dismissedLinks
                            ) {
                                GuestLinkCard(target: target, guest: guest)
                            }
                        }
                    }
                }
            }

            if !transfers.isEmpty {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Settle up").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text(transfers.count == 1 ? "1 payment settles everyone" : "\(transfers.count) payments settle everyone")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 0, trailing: 20))
                    .listRowBackground(Color.clear)
                }
                Section {
                    ForEach(Array(transfers.enumerated()), id: \.offset) { _, transfer in
                        settleRow(transfer, ledger: ledger, group: group, me: me)
                    }
                }
            }

            heading("Expenses")
            if ledger.activeExpenses.isEmpty && ledger.activePayments.isEmpty {
                Section {
                    Text("Tap + to add the first expense.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(days(ledger), id: \.self) { day in
                Section {
                    ForEach(items(on: day, ledger: ledger)) { item in
                        itemRow(item, ledger: ledger, summary: summary)
                    }
                } header: {
                    Text(dayTitle(day))
                }
            }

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

    // MARK: - Header and net

    private func header(_ ledger: SplitLedger, group: SplitGroup, me: UUID) -> some View {
        let isPair = ledger.isPair(me: me)
        return VStack(spacing: 8) {
            AvatarStack(members: orderedMembers(ledger, me: me), size: 46, limit: 4)
            Text(isPair ? (ledger.other(than: me)?.displayName ?? group.name) : group.name)
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text("\(isPair ? "Just you two" : "\(ledger.members.count) people") · \(group.currency) · Created \(group.createdAt.formatted(.dateTime.day().month(.abbreviated)))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func netCard(_ summary: GroupSummary, place: String) -> some View {
        let net = summary.myNet
        return VStack(spacing: 2) {
            Text(net == 0 ? "\(place), you're settled up" : (net > 0 ? "\(place), you're owed" : "\(place), you owe"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if net != 0 {
                Text(hkd(abs(net)))
                    .font(.system(size: 36, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(net > 0 ? Color.moneyOwed : Color.moneyOwe)
            }
            Text("Spent together \(hkd(summary.spentTogether)) · your share \(hkd(summary.myShare))")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func heading(_ title: String) -> some View {
        Section {
            Text(title)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 0, trailing: 20))
                .listRowBackground(Color.clear)
        }
    }

    // MARK: - Balances and settle up

    // "Greg owes you HK$180.00" in green, "You owe Ken HK$40.00" in red.
    private func balanceRow(_ member: SplitMember, summary: GroupSummary, ledger: SplitLedger,
                            target: GuestLinkTarget?) -> some View {
        let pair = summary.pair(with: member.id)
        let theirNet = ledger.balances[member.id] ?? 0
        let first = firstName(member.displayName)
        let text: String
        let amount: Int
        let color: Color
        if pair > 0 {
            (text, amount, color) = ("\(first) owes you", pair, .moneyOwed)
        } else if pair < 0 {
            (text, amount, color) = ("You owe \(first)", -pair, .moneyOwe)
        } else if theirNet > 0 {
            (text, amount, color) = ("\(first) gets back", theirNet, .secondary)
        } else if theirNet < 0 {
            (text, amount, color) = ("\(first) owes others", -theirNet, .secondary)
        } else {
            (text, amount, color) = ("\(first) is settled up", 0, .secondary)
        }
        return HStack(spacing: 12) {
            HStack(spacing: 12) {
                MemberAvatar(name: member.displayName, id: member.id, size: 34, photo: member.photo)
                VStack(alignment: .leading, spacing: 1) {
                    Text(text)
                    if let detail = member.isOnCentre ? member.collegeName : "Not on Centre" {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if amount > 0 {
                    Text(hkd(amount))
                        .font(.body.bold())
                        .monospacedDigit()
                        .foregroundStyle(color)
                }
            }
            .accessibilityElement(children: .combine)
            .contextMenu {
                Button("Rename \(first)", systemImage: "pencil") { startRenaming(member) }
            }
            .alert(
                merging.map { "Is \($0.guest.displayName) \($0.into.id == summary.me ? "you" : $0.into.displayName)?" } ?? "",
                isPresented: Binding(get: { merging?.guest.id == member.id }, set: { if !$0 { merging = nil } }),
                presenting: merging
            ) { pick in
                Button("Yes, merge them") { store.merge(pick.guest.id, into: pick.into.id, in: groupID) }
                Button("Cancel", role: .cancel) {}
            } message: { pick in
                Text("Everything \(pick.guest.displayName) paid or owes moves to \(pick.into.id == summary.me ? "you" : pick.into.displayName), for everyone in the group.")
            }
            if let target {
                Menu {
                    Button("Link to someone I split with", systemImage: "link") {
                        pickingGuestFor = target.member.id
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .accessibilityLabel("More for \(member.displayName)")
            } else if !member.isOnCentre {
                NotOnCentreMenu(
                    name: member.displayName,
                    owesYouCents: max(pair, 0),
                    groupName: ledger.isPair(me: summary.me) ? nil : ledger.group?.name,
                    joinedAs: ledger.members.values
                        .filter { $0.isOnCentre }
                        .sorted { $0.displayName < $1.displayName },
                    me: summary.me,
                    onJoinedAs: { merging = (member, $0) },
                    onRename: { startRenaming(member) },
                    onCentre: friendOnCentre(named: member.displayName).map { friend in
                        { store.link(member.id, to: friend, in: groupID) }
                    },
                    onInvite: { inviting = true }
                )
            }
        }
        .buttonStyle(.borderless)
    }

    // A friend on Centre with this guest's name, from another group: most
    // likely them. Nil if it can't be shared with them or it's ambiguous.
    private func friendOnCentre(named name: String) -> String? {
        let matches = store.friends(except: groupID)
            .filter { $0.isOnCentre && $0.nameKey == SplitFriend.key(name) }
        return matches.count == 1 ? matches[0].participantID : nil
    }

    private func startRenaming(_ member: SplitMember) {
        memberName = member.displayName
        renamingMember = member
    }

    // A typed payment, up to what's owed. Nil if it isn't an amount.
    static func paidCents(_ typed: String, owed: Int) -> Int? {
        guard let cents = ExpenseEditingSession.amountInCents(from: typed), cents <= owed else { return nil }
        return cents
    }

    // "Greg pays you HK$180.00" with Remind and Mark paid.
    private func settleRow(_ transfer: SplitEngine.Transfer, ledger: SplitLedger, group: SplitGroup, me: UUID) -> some View {
        let from = name(transfer.from, in: ledger, me: me)
        let to = name(transfer.to, in: ledger, me: me).lowercasedIfYou
        let color: Color = transfer.to == me ? .moneyOwed : (transfer.from == me ? .moneyOwe : .primary)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(from) \(transfer.from == me ? "pay" : "pays") \(to)")
                    .font(.body.weight(.semibold))
                Text(hkd(transfer.amountCents))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
            Spacer()
            if transfer.to == me {
                ShareLink(item: SplitStore.reminder(
                    to: firstName(ledger.members[transfer.from]?.displayName ?? from),
                    amountCents: transfer.amountCents,
                    group: ledger.isPair(me: me) ? nil : group.name
                )) {
                    Text("Remind")
                }
                .buttonStyle(.centreSmallSecondary)
            }
            Button("Mark paid") {
                paidAmount = ExpenseEditingDraft.formattedAmount(transfer.amountCents)
                settling = transfer
            }
                .buttonStyle(.centreSmall)
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 2)
    }

    // MARK: - Expenses by day

    private enum Item: Identifiable {
        case expense(SplitExpense)
        case payment(SplitPayment)

        var id: UUID {
            switch self {
            case .expense(let expense): expense.id
            case .payment(let payment): payment.id
            }
        }

        var date: Date {
            switch self {
            case .expense(let expense): expense.date
            case .payment(let payment): payment.date
            }
        }
    }

    private func days(_ ledger: SplitLedger) -> [Date] {
        let calendar = Calendar.current
        let all = ledger.activeExpenses.map(\.date) + ledger.activePayments.map(\.date)
        return Array(Set(all.map { calendar.startOfDay(for: $0) })).sorted(by: >)
    }

    private func items(on day: Date, ledger: SplitLedger) -> [Item] {
        let calendar = Calendar.current
        let all = ledger.activeExpenses.map(Item.expense) + ledger.activePayments.map(Item.payment)
        return all.filter { calendar.isDate($0.date, inSameDayAs: day) }.sorted { $0.date > $1.date }
    }

    // "Today", "Yesterday", or "Wed 3 Dec".
    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    @ViewBuilder
    private func itemRow(_ item: Item, ledger: SplitLedger, summary: GroupSummary) -> some View {
        let me = summary.me
        switch item {
        case .expense(let expense):
            Button {
                editing = expense
            } label: {
                HStack(spacing: 12) {
                    itemIcon("receipt", fill: Color(.tertiarySystemFill), ink: .primary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(expense.title)
                            .font(.body.weight(.semibold))
                            .lineLimit(1)
                        Text("\(name(expense.paidBy, in: ledger, me: me)) paid \(paidText(expense, groupCurrency: ledger.group?.currency ?? "HKD"))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 8)
                    involvementText(summary.involvement(in: expense))
                }
                .foregroundStyle(.primary)
            }
            .swipeActions {
                Button("Delete", role: .destructive) { store.delete(expense, in: groupID) }
            }
        case .payment(let payment):
            HStack(spacing: 12) {
                itemIcon("arrow.left.arrow.right", fill: .moneyOwed, ink: .white)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(name(payment.from, in: ledger, me: me)) paid \(name(payment.to, in: ledger, me: me).lowercasedIfYou)")
                        .font(.body.weight(.semibold))
                    Text("Settle-up payment")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(hkd(payment.amountCents))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
        }
    }

    // "HK$160.00", or "¥3,400 (≈ HK$170.00)" for another currency.
    private func paidText(_ expense: SplitExpense, groupCurrency: String) -> String {
        guard let currency = expense.currency else { return Money.format(expense.amountCents, groupCurrency) }
        let original = Money.format(expense.amountCents, currency)
        guard let estimate = expense.groupAmountCents else { return "\(original) · estimate when online" }
        return "\(original) (≈ \(Money.format(estimate, groupCurrency)))"
    }

    private func itemIcon(_ symbol: String, fill: Color, ink: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(ink)
            .frame(width: 40, height: 40)
            .background(fill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func involvementText(_ involvement: GroupSummary.Involvement) -> some View {
        switch involvement {
        case .lent(let cents):
            moneyWords("you lent", cents, color: .moneyOwed)
        case .borrowed(let cents):
            moneyWords("you borrowed", cents, color: .moneyOwe)
        case .notInvolved:
            Text("not involved")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func moneyWords(_ words: String, _ cents: Int, color: Color) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(words).font(.caption)
            Text(hkd(cents)).font(.subheadline.bold()).monospacedDigit()
        }
        .foregroundStyle(color)
    }
}

private extension String {
    // "You paid you" never appears; "Greg paid You" reads "Greg paid you".
    var lowercasedIfYou: String { self == "You" ? "you" : self }
}
