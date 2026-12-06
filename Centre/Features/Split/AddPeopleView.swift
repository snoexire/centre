import SwiftUI

// Add people to a group: friends from your other groups with one tap,
// or anyone else as a guest by name. Changes are saved on Done.
struct AddPeopleView: View {
    let groupID: UUID

    @Environment(SplitStore.self)
    private var store

    @Environment(\.dismiss)
    private var dismiss

    @State private var adding: [String] = []
    @State private var guestName = ""
    @State private var inviting = false

    private var ledger: SplitLedger? { store.groups[groupID] }
    private var groupName: String { ledger?.group?.name ?? "this group" }

    private func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }

    // Names already in this group or about to be added.
    private var taken: Set<String> {
        Set((ledger?.members.values.map(\.displayName) ?? []).map(normalized))
    }

    private var friends: [AddPeopleView.Friend] {
        Self.friends(of: groupID, in: store)
    }

    struct Friend: Identifiable, Equatable {
        let id: UUID
        let name: String
        let fromGroup: String
        // Only known from a split with just the two of you.
        var isPair = false
        var isOnCentre = false
    }

    // People from your other groups, once each by name, newest group first.
    static func friends(of groupID: UUID, in store: SplitStore) -> [Friend] {
        var seen = Set<String>()
        var result: [Friend] = []
        for ledger in store.sortedGroups {
            guard let group = ledger.group, group.id != groupID else { continue }
            let me = store.me(in: group.id)
            for member in ledger.members.values.sorted(by: { $0.displayName < $1.displayName })
            where member.id != me {
                let key = member.displayName.trimmingCharacters(in: .whitespaces).lowercased()
                if seen.insert(key).inserted {
                    result.append(Friend(id: member.id, name: member.displayName, fromGroup: group.name,
                                         isPair: store.isPair(ledger), isOnCentre: member.isOnCentre))
                }
            }
        }
        return result
    }

    var body: some View {
        List {
            Section {
                inviteCard
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            if !friends.isEmpty {
                Section("Your friends") {
                    ForEach(friends) { friend in
                        friendRow(friend)
                    }
                }
            }

            Section {
                ForEach(adding.filter { name in !friends.contains { normalized($0.name) == normalized(name) } }, id: \.self) { name in
                    HStack(spacing: 12) {
                        MemberAvatar(name: name, id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, size: 34)
                        Text(name).font(.body.weight(.semibold))
                        Spacer()
                        addedLabel
                    }
                }
                HStack(spacing: 10) {
                    TextField("Name", text: $guestName)
                        .textContentType(.name)
                        .onSubmit(addGuest)
                    Button("Add guest", action: addGuest)
                        .buttonStyle(.centreSmallSecondary)
                        .disabled(!canAddGuest)
                }
            } header: {
                Text("Not on Centre yet")
            } footer: {
                Text("If they join later, they tap \"That's me\" on their name and keep their expenses.")
            }
        }
        .listStyle(.insetGrouped)
        .sheet(isPresented: $inviting) {
            NavigationStack { InviteView(groupID: groupID) }
        }
        .navigationTitle("Add people")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: done)
                    .buttonStyle(.glassProminent)
            }
        }
    }

    // Friends with Centre join with the group's link or code.
    private var inviteCard: some View {
        Button {
            inviting = true
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "person.2.badge.plus")
                    .font(.title)
                    .padding(.bottom, 4)
                Text("Invite with a link or code")
                    .font(.body.weight(.semibold))
                Text("Friends with Centre join \(Text(groupName).bold()) and see every change straight away.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .padding(20)
            .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func friendRow(_ friend: Friend) -> some View {
        let key = normalized(friend.name)
        let inGroup = taken.contains(key)
        let isAdding = adding.contains { normalized($0) == key }
        return HStack(spacing: 12) {
            MemberAvatar(name: friend.name, id: friend.id, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(friend.name.split(separator: " ").first.map(String.init) ?? friend.name)
                    .font(.body.weight(.semibold))
                Text(inGroup ? "Already in \(groupName)" : (friend.isPair ? "Split with just you" : "from \(friend.fromGroup)"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isAdding {
                Button {
                    adding.removeAll { normalized($0) == key }
                } label: {
                    addedLabel
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Added \(friend.name). Tap to undo")
            } else if !inGroup {
                Button {
                    adding.append(friend.name)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add \(friend.name)")
            }
        }
    }

    private var addedLabel: some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark")
            Text("Added")
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.moneyOwed)
    }

    private var canAddGuest: Bool {
        let key = normalized(guestName)
        return !key.isEmpty && !taken.contains(key) && !adding.contains { normalized($0) == key }
    }

    private func addGuest() {
        guard canAddGuest else { return }
        adding.append(String(guestName.trimmingCharacters(in: .whitespaces).prefix(40)))
        guestName = ""
    }

    private func done() {
        for name in adding {
            store.addGuest(named: name, to: groupID)
        }
        dismiss()
    }
}
