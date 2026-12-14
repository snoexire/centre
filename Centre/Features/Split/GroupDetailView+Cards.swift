import Foundation
import SwiftUI
import UIKit

extension GroupDetailView {
    // The group's code with Copy code / Share link once it's been shared;
    // before that, one button that shares it.
    @ViewBuilder
    var inviteCard: some View {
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

    // MARK: - Header and net

    func summarySection(_ ledger: SplitLedger, group: SplitGroup, summary: GroupSummary, me: UUID) -> some View {
        Section {
            header(ledger, group: group, me: me)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            netCard(summary, place: ledger.isPair(me: me)
                    ? "With \(firstName(ledger.other(than: me)?.displayName ?? group.name))" : "In this group")
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        }
    }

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
}
