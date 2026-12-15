import Foundation
import SwiftUI

// The chooser: the payment at the top, then A group / One person, then
// your groups or your friends (SplitChooser.html).
extension SplitPaymentSheet {
    var chooser: some View {
        List {
            Section {
                VStack(spacing: 2) {
                    Text(isMany ? "\(expenses.count) payments" : Self.whenText(
                        place: ExpensePlaceAnnotation.displayText(in: expense.merchant),
                        date: expense.date
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    Text(hkd(expenses.reduce(0) { $0 + $1.amountInCents }))
                        .font(.system(size: 40, weight: .bold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text(isMany ? "Who are you splitting them with?" : "Who are you splitting it with?")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 14, trailing: 0))

                HStack(spacing: 10) {
                    modeTile(.group, title: "A group", symbol: "person.3.fill")
                    modeTile(.person, title: "One person", symbol: "person.fill")
                }
                .listRowInsets(EdgeInsets())

                // The section's last row has its bottom corners rounded off,
                // which would cut the selected tile's outline.
                Color.clear
                    .frame(height: 2)
                    .listRowInsets(EdgeInsets())
                    .accessibilityHidden(true)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            switch mode {
            case .group: groupsSection
            case .person: peopleSection
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(16)
        .environment(\.defaultMinListRowHeight, 0)
        .contentMargins(.top, 4, for: .scrollContent)
        .navigationTitle("Split")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
        }
    }

    private func modeTile(_ value: Mode, title: String, symbol: String) -> some View {
        let selected = mode == value
        return Button {
            withAnimation(reduceMotion ? nil : .snappy) { mode = value }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.title2)
                    .frame(height: 28)
                Text(title)
                    .font(.body.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            // The outline is a filled shape behind an inset card: a stroke
            // drew uneven corners here.
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(selected ? Color.primary : Color.centreCard)
                    RoundedRectangle(cornerRadius: 15.5, style: .continuous)
                        .fill(Color.centreCard)
                        .padding(2.5)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // Your groups, the most recently used first, then New Split.
    private var groupsSection: some View {
        Section {
            ForEach(Self.recentGroups(in: store), id: \.group?.id) { ledger in
                if let group = ledger.group {
                    let row = HStack(spacing: 12) {
                        AvatarStack(members: Self.others(in: ledger, me: store.me(in: group.id)))
                            .frame(width: 76, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name)
                                .font(.body.weight(.semibold))
                                .lineLimit(1)
                            Text(Self.groupDetail(ledger))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    if isMany {
                        Button { open(group.id) } label: { row.contentShape(Rectangle()) }
                            .tint(.primary)
                    } else {
                        NavigationLink(value: group.id) { row }
                    }
                }
            }
            Button {
                creatingGroup = true
            } label: {
                Label("New group", systemImage: "plus")
                    .font(.body.weight(.semibold))
            }
        } header: {
            Text("Your groups")
        }
    }

    // Your friends, searchable; typing a new name splits with someone new.
    private var peopleSection: some View {
        PeopleSearch(title: "Your friends", friends: store.friends(), action: .open,
                     detail: personDetail, onPick: splitWith)
    }

    // "Not on Centre · owes you HK$40.00", or the group they're from.
    private func personDetail(_ friend: SplitFriend) -> Text {
        var parts: [Text] = []
        if !friend.isOnCentre {
            parts.append(Text("Not on Centre").foregroundStyle(.secondary))
        }
        if let pair = store.pairGroup(with: friend),
           let me = store.me(in: pair),
           let balance = store.groups[pair]?.balances[me] {
            if balance > 0 {
                parts.append(Text("owes you \(hkd(balance))").foregroundStyle(Color.moneyOwed))
            } else if balance < 0 {
                parts.append(Text("you owe \(hkd(-balance))").foregroundStyle(Color.moneyOwe))
            } else {
                parts.append(Text("Settled up").foregroundStyle(.secondary))
            }
        } else if !friend.isPair {
            parts.append(Text("from \(friend.fromGroup)").foregroundStyle(.secondary))
        }
        guard var text = parts.first else { return Text("") }
        for part in parts.dropFirst() {
            text = Text("\(text)\(Text(" · ").foregroundStyle(.secondary))\(part)")
        }
        return text
    }

    private static func others(in ledger: SplitLedger, me: UUID?) -> [SplitMember] {
        ledger.members.values
            .filter { $0.id != me }
            .sorted { $0.displayName < $1.displayName }
    }

    private static func groupDetail(_ ledger: SplitLedger) -> String {
        let people = "\(ledger.members.count) people"
        guard let used = ledger.activeExpenses.first?.date else { return people }
        let relative = used.formatted(.relative(presentation: .named, unitsStyle: .wide))
        return "\(people) · used \(relative)"
    }
}
