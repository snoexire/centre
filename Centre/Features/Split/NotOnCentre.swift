import SwiftUI

// The ⋯ button on someone who isn't on Centre here: say they joined
// under another name, share the group with them if a friend with their
// name is on Centre, invite them, or remind them what they owe you.
struct NotOnCentreMenu: View {
    let name: String
    let owesYouCents: Int
    // The group the reminder is for; nil for a split with just them.
    let groupName: String?
    // People on Centre in the group this guest could be.
    var joinedAs: [SplitMember] = []
    var me: UUID?
    var onJoinedAs: (SplitMember) -> Void = { _ in }
    var onRename: (() -> Void)?
    // Set when a friend with this name is on Centre: share with them.
    var onCentre: (() -> Void)?
    let onInvite: () -> Void

    private var firstName: String {
        String(name.split(separator: " ").first ?? Substring(name))
    }

    var body: some View {
        Menu {
            if !joinedAs.isEmpty {
                Menu("\(firstName) joined as…", systemImage: "person.2") {
                    ForEach(joinedAs) { member in
                        Button(member.id == me ? "You" : member.displayName) { onJoinedAs(member) }
                    }
                }
            }
            if let onCentre {
                Button("Share with \(firstName) on Centre", systemImage: "person.crop.circle.badge.checkmark",
                       action: onCentre)
            }
            Button("Invite to Centre", systemImage: "person.badge.plus", action: onInvite)
            if let onRename {
                Button("Rename \(firstName)", systemImage: "pencil", action: onRename)
            }
            if owesYouCents > 0 {
                ShareLink(item: SplitStore.reminder(to: firstName, amountCents: owesYouCents, group: groupName)) {
                    Label("Remind about \(hkd(owesYouCents))", systemImage: "bell")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .frame(height: 20)
        }
        .buttonStyle(.centreSmallSecondary)
        .accessibilityLabel("More for \(name)")
    }
}

// Shown after a payment is split with people who aren't on Centre, so
// they hear about it: each one with what they owe and a Send button.
struct LetThemKnowView: View {
    struct Person: Identifiable {
        let id: UUID
        let name: String
        let owesCents: Int
    }

    let title: String
    // The group the reminder is for; nil for a split with just them.
    let groupName: String?
    let people: [Person]
    let groupID: UUID
    let onDone: () -> Void

    @State private var inviting = false

    private func firstName(_ name: String) -> String {
        String(name.split(separator: " ").first ?? Substring(name))
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(Color.moneyOwed)
                    Text(people.count == 1 ? "Let \(firstName(people[0].name)) know" : "Let them know")
                        .font(.title2.bold())
                    Text("\(title) is split. \(people.count == 1 ? "\(firstName(people[0].name)) isn't" : "They aren't") on Centre, so send a message.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(people) { person in
                    HStack(spacing: 12) {
                        MemberAvatar(name: person.name, id: person.id, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(person.name)
                                .font(.body.weight(.semibold))
                            Text(person.owesCents > 0 ? "owes you \(hkd(person.owesCents))" : "Not on Centre")
                                .font(.footnote)
                                .foregroundStyle(person.owesCents > 0 ? Color.moneyOwed : .secondary)
                                .monospacedDigit()
                        }
                        Spacer()
                        ShareLink(item: person.owesCents > 0
                                  ? SplitStore.reminder(to: firstName(person.name), amountCents: person.owesCents, group: groupName)
                                  : SplitStore.invite(to: firstName(person.name))) {
                            Text("Send")
                        }
                        .buttonStyle(.centreSmall)
                    }
                    .padding(.vertical, 2)
                }
            } footer: {
                Text("Send tells them what they owe.")
            }
            Section {
                Button {
                    inviting = true
                } label: {
                    Label(people.count == 1 ? "Invite \(firstName(people[0].name)) to see it in Centre" : "Invite them to see it in Centre",
                          systemImage: "person.badge.plus")
                        .font(.body.weight(.semibold))
                }
            }
        }
        .sheet(isPresented: $inviting) {
            NavigationStack { InviteView(groupID: groupID) }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Split")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: onDone)
                    .buttonStyle(.glassProminent)
            }
        }
    }
}
