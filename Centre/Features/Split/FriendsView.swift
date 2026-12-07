import SwiftUI

// Everyone from your groups: who's on Centre, and the groups you share
// with each. Friends come from groups; there's nothing to add here.
struct FriendsView: View {
    @Environment(SplitStore.self)
    private var store

    var body: some View {
        let friends = store.friends()
        List {
            if friends.isEmpty {
                ContentUnavailableView("No friends yet", systemImage: "person.2",
                                       description: Text("People you split with show up here."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(friends) { friend in
                        NavigationLink {
                            FriendDetailView(friend: friend)
                        } label: {
                            HStack(spacing: 12) {
                                MemberAvatar(name: friend.name, id: friend.memberID, size: 40, photo: friend.photo)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(friend.name).font(.body.weight(.semibold))
                                    Text(friend.isOnCentre ? "On Centre" : "Not on Centre")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } footer: {
                    Text("Friends on Centre see a group in their own Centre as soon as you add them.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Friends")
    }
}

private struct FriendDetailView: View {
    let friend: SplitFriend

    @Environment(SplitStore.self)
    private var store

    var body: some View {
        let shared = store.groups(with: friend)
        List {
            Section {
                VStack(spacing: 8) {
                    MemberAvatar(name: friend.name, id: friend.memberID, size: 72, photo: friend.photo)
                    Text(friend.name).font(.title2.bold())
                    Text(friend.isOnCentre ? "On Centre" : "Not on Centre")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section("Groups together") {
                ForEach(shared, id: \.group?.id) { ledger in
                    if let group = ledger.group {
                        NavigationLink(group.name) { GroupDetailView(groupID: group.id) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationBarTitleDisplayMode(.inline)
    }
}
