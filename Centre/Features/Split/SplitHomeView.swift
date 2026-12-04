import SwiftUI

// The Split tab: your groups and where you stand in each.
struct SplitHomeView: View {
    @Environment(SplitStore.self)
    private var store

    @State private var creatingGroup = false

    var body: some View {
        NavigationStack {
            List {
                if store.sortedGroups.isEmpty {
                    VStack(spacing: 16) {
                        SplitRibbons()
                            .frame(height: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        Text("Split with friends")
                            .font(.title.bold())
                        Text("Share a dinner, taxi or trip. No account, no ads, no daily limits.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("New Group") { creatingGroup = true }
                            .buttonStyle(SplitButtonStyle())
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } else {
                    SplitRibbons()
                        .frame(height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    ForEach(store.sortedGroups, id: \.group?.id) { ledger in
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
            .navigationTitle("Split")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New Group", systemImage: "plus") { creatingGroup = true }
                }
            }
            .sheet(isPresented: $creatingGroup) {
                NavigationStack { NewGroupView() }
            }
        }
    }
}

private struct GroupRow: View {
    let ledger: SplitLedger
    let me: UUID?

    var body: some View {
        let balance = me.flatMap { ledger.balances[$0] } ?? 0
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(ledger.group?.name ?? "Group").font(.headline)
                Text("\(ledger.members.count) people").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            BalanceText(cents: balance)
        }
    }
}

// "You're owed HK$200.00" / "You owe HK$100.00" / "Settled up".
struct BalanceText: View {
    let cents: Int

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if cents == 0 {
                Text("Settled up").foregroundStyle(.secondary)
            } else {
                Text(cents > 0 ? "You're owed" : "You owe")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(hkd(abs(cents)))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(cents > 0 ? Color.splitBlue : Color.splitRose)
            }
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
                    store.createGroup(
                        name: name.trimmingCharacters(in: .whitespaces),
                        myName: myName.trimmingCharacters(in: .whitespaces).isEmpty ? "Me" : myName,
                        guests: guests
                    )
                    dismiss()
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
