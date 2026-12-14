import Foundation
import SwiftUI

extension GroupDetailView {
    private func heading(_ title: String) -> some View {
        Section {
            Text(title)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 0, trailing: 20))
                .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    func balancesSection(_ others: [SplitMember], guests: [GuestLinkCandidate],
                         ledger: SplitLedger, summary: GroupSummary) -> some View {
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
    }

    @ViewBuilder
    func settleSection(_ transfers: [SplitEngine.Transfer], ledger: SplitLedger,
                       group: SplitGroup, me: UUID) -> some View {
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
    }

    // MARK: - Expenses by day

    enum Item: Identifiable {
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
    func expensesSection(_ ledger: SplitLedger, summary: GroupSummary) -> some View {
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
    }
}
