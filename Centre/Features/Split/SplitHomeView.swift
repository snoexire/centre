import SwiftUI

// The Split tab: where you stand overall, then each group.
struct SplitHomeView: View {
    @Environment(SplitStore.self)
    private var store

    @State private var creatingGroup = false
    @State private var joining = false

    // Your balance in every group: positive is owed to you.
    private var myBalances: [Int] {
        store.sortedGroups.compactMap { ledger in
            ledger.group.flatMap { store.me(in: $0.id) }.map { ledger.balances[$0] ?? 0 }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.sortedGroups.isEmpty {
                    ContentUnavailableView {
                        Label {
                            Text("No groups yet")
                        } icon: {
                            Image("SplitGlyph")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 56, height: 56)
                        }
                    } description: {
                        Text("Split a dinner, taxi or trip with friends.")
                    } actions: {
                        Button("New Group") { creatingGroup = true }
                            .buttonStyle(.centrePrimaryCompact)
                    }
                } else {
                    list
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Split")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Join with code") { joining = true }
                        .fontWeight(.semibold)
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New Group", systemImage: "plus") { creatingGroup = true }
                        .buttonStyle(.glassProminent)
                }
            }
            .sheet(isPresented: $creatingGroup) {
                NavigationStack { NewGroupView() }
            }
            .sheet(isPresented: $joining) {
                NavigationStack { JoinWithCodeView() }
            }
            .task { await store.fillMissingEstimates() }
        }
    }

    private var list: some View {
        List {
            Section {
                OverallCard(balances: myBalances)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            if !store.sortedPairs.isEmpty {
                heading("People")
                Section {
                    ForEach(store.sortedPairs, id: \.group?.id) { ledger in
                        if let group = ledger.group {
                            NavigationLink {
                                GroupDetailView(groupID: group.id)
                            } label: {
                                PersonRow(ledger: ledger, me: store.me(in: group.id))
                            }
                        }
                    }
                }
            }

            if !store.sortedRealGroups.isEmpty {
                heading("Groups")
                Section {
                    ForEach(store.sortedRealGroups, id: \.group?.id) { ledger in
                        if let group = ledger.group {
                            NavigationLink {
                                GroupDetailView(groupID: group.id)
                            } label: {
                                GroupRow(ledger: ledger, me: store.me(in: group.id))
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(12)
        .scrollContentBackground(.hidden)
        .navigationLinkIndicatorVisibility(.hidden)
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
}

// A split with one person: their picture, name, and where you stand.
private struct PersonRow: View {
    let ledger: SplitLedger
    let me: UUID?

    var body: some View {
        let other = ledger.other(than: me)
        let balance = me.flatMap { ledger.balances[$0] } ?? 0
        HStack(spacing: 12) {
            if let other {
                MemberAvatar(name: other.displayName, id: other.id, size: 40)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(other?.displayName ?? ledger.group?.name ?? "Someone")
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                if other?.isOnCentre == false {
                    Text("Not on Centre")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            BalanceText(cents: balance)
        }
        .padding(.vertical, 2)
    }
}

// "Overall, you're owed HK$420.00" with Owed to you / You owe tiles.
struct OverallCard: View {
    let balances: [Int]

    var body: some View {
        let net = balances.reduce(0, +)
        let owedToYou = balances.filter { $0 > 0 }.reduce(0, +)
        let youOwe = -balances.filter { $0 < 0 }.reduce(0, +)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(net == 0 ? "Overall" : (net > 0 ? "Overall, you're owed" : "Overall, you owe"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(net == 0 ? "Settled up" : hkd(abs(net)))
                    .font(.largeTitle.bold())
                    .monospacedDigit()
                    .foregroundStyle(net == 0 ? Color.primary : (net > 0 ? Color.moneyOwed : Color.moneyOwe))
            }
            HStack(spacing: 10) {
                tile("Owed to you", cents: owedToYou, color: .moneyOwed)
                tile("You owe", cents: youOwe, color: .moneyOwe)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func tile(_ title: String, cents: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(hkd(cents))
                .font(.headline.bold())
                .monospacedDigit()
                .foregroundStyle(cents == 0 ? Color.secondary : color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(.systemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct GroupRow: View {
    let ledger: SplitLedger
    let me: UUID?

    // You first, then everyone else by name.
    private var members: [SplitMember] {
        ledger.members.values.sorted {
            ($0.id == me ? 0 : 1, $0.displayName) < ($1.id == me ? 0 : 1, $1.displayName)
        }
    }

    var body: some View {
        let balance = me.flatMap { ledger.balances[$0] } ?? 0
        HStack(spacing: 12) {
            AvatarStack(members: members)
                .frame(width: 72, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(ledger.group?.name ?? "Group")
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Text("\(ledger.members.count) people · \(ledger.group?.currency ?? "HKD")")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            BalanceText(cents: balance)
        }
        .padding(.vertical, 2)
    }
}

// "you're owed HK$320.00" in green, "you owe HK$85.00" in red, or
// "Settled up". Always words with the colour.
struct BalanceText: View {
    let cents: Int

    var body: some View {
        if cents == 0 {
            Text("Settled up")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            let color = cents > 0 ? Color.moneyOwed : Color.moneyOwe
            VStack(alignment: .trailing, spacing: 0) {
                Text(cents > 0 ? "you're owed" : "you owe")
                    .font(.caption)
                Text(hkd(abs(cents)))
                    .font(.body.bold())
                    .monospacedDigit()
            }
            .foregroundStyle(color)
            .accessibilityElement(children: .combine)
        }
    }
}

struct NewGroupView: View {
    @Environment(SplitStore.self)
    private var store

    @Environment(\.dismiss)
    private var dismiss

    @AppStorage(SplitStore.myNameKey)
    private var myName = ""

    // Called with the new group instead of only closing, when making a
    // group is one step of a larger flow (splitting a payment).
    var onCreated: ((UUID) -> Void)?

    @State private var name = ""
    @State private var guests: [String] = []
    @State private var newGuest = ""

    var body: some View {
        Form {
            Section("Group") {
                TextField("Name, like Hotpot Friday", text: $name)
            }
            Section {
                TextField("Your name", text: $myName)
            } header: {
                Text("You")
            } footer: {
                Text("Friends see this name in the group.")
            }
            Section {
                ForEach(guests, id: \.self) { Text($0) }
                    .onDelete { guests.remove(atOffsets: $0) }
                HStack {
                    TextField("Friend's name", text: $newGuest)
                        .onSubmit(addGuest)
                    Button("Add", action: addGuest)
                        .disabled(newGuest.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Friends")
            } footer: {
                Text("Friends are added by name for now. Inviting them to the group in their own Centre comes with iCloud sharing.")
            }
        }
        .navigationTitle("New Group")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Create") {
                    addGuest()
                    let groupID = store.createGroup(
                        name: name.trimmingCharacters(in: .whitespaces),
                        myName: myName.trimmingCharacters(in: .whitespaces).isEmpty ? "Me" : myName,
                        guests: guests
                    )
                    dismiss()
                    onCreated?(groupID)
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func addGuest() {
        let trimmed = newGuest.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !guests.contains(trimmed) else { return }
        guests.append(trimmed)
        newGuest = ""
    }
}

// Join a friend's group with their 6-character code (K7Q-2MX). Joining
// needs iCloud sharing (Split phase 2), so for now this explains that.
struct JoinWithCodeView: View {
    @Environment(\.dismiss)
    private var dismiss

    @State private var code = ""

    var body: some View {
        Form {
            Section {
                TextField("K7Q-2MX", text: $code)
                    .font(.title2.monospaced().weight(.semibold))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.center)
                    .disabled(true)
            } footer: {
                Text("Joining a friend's group with a code comes with iCloud sharing in a later update. For now, ask them to add you to their group by name.")
            }
        }
        .navigationTitle("Join with code")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
    }
}
