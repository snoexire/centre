import Foundation
import SwiftUI
import UIKit

extension GroupDetailView {
    // MARK: - Balances and settle up

    // "Greg owes you HK$180.00" in green, "You owe Ken HK$40.00" in red.
    func balanceRow(_ member: SplitMember, summary: GroupSummary, ledger: SplitLedger,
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

    // "Greg pays you HK$180.00" with Remind and Mark paid.
    func settleRow(_ transfer: SplitEngine.Transfer, ledger: SplitLedger, group: SplitGroup, me: UUID) -> some View {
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

    @ViewBuilder
    func itemRow(_ item: Item, ledger: SplitLedger, summary: GroupSummary) -> some View {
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
