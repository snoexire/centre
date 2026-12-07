import SwiftUI

// The one way to add people: a search box over your friends. Typing a name
// shows the friends who have it, so the same person isn't added twice by
// accident. Someone new is a separate row you tap on purpose: "Add “Leo”",
// or "Add a different “Leo”" when a Leo already exists.
struct PeopleSearch: View {
    enum Action { case add, open }

    let title: String
    let friends: [SplitFriend]
    // Names already here (in the group, or picked), so the same name again
    // is offered as a different person.
    var takenNames: Set<String> = []
    var action = Action.add
    var detail: (SplitFriend) -> Text = { Text($0.summary).foregroundStyle(.secondary) }
    let onPick: (SplitFriend) -> Void

    @State private var query = ""

    private var typed: String { query.trimmingCharacters(in: .whitespaces) }
    private var matches: [SplitFriend] { Self.matches(for: typed, in: friends) }
    private var newPersonTitle: String? {
        Self.newPersonTitle(for: typed, friends: friends, takenNames: takenNames)
    }

    var body: some View {
        Section {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search or type a new name", text: $query)
                    .textContentType(.name)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(submit)
            }
            ForEach(matches) { friend in
                Button { pick(friend) } label: { row(friend) }
                    .buttonStyle(.plain)
            }
            if let newPersonTitle {
                Button {
                    pick(.guest(named: String(typed.prefix(40))))
                } label: {
                    Label(newPersonTitle, systemImage: "plus")
                        .font(.body.weight(.semibold))
                }
            }
        } header: {
            Text(title)
        } footer: {
            if friends.isEmpty && typed.isEmpty {
                Text("Type a name to add someone. People you split with show up here next time.")
            }
        }
    }

    private func row(_ friend: SplitFriend) -> some View {
        HStack(spacing: 12) {
            MemberAvatar(name: friend.name, id: friend.memberID, size: 34, photo: friend.photo)
            VStack(alignment: .leading, spacing: 1) {
                Text(friend.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                detail(friend)
                    .font(.footnote)
                    .monospacedDigit()
            }
            Spacer()
            switch action {
            case .add:
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.primary)
            case .open:
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func pick(_ friend: SplitFriend) {
        query = ""
        onPick(friend)
    }

    // Return picks the friend with exactly that name, or adds someone new
    // when no friend's name contains it. Otherwise the list decides.
    private func submit() {
        if let exact = matches.first(where: { $0.nameKey == SplitFriend.key(typed) }) {
            pick(exact)
        } else if matches.isEmpty, newPersonTitle != nil {
            pick(.guest(named: String(typed.prefix(40))))
        }
    }

    // Names starting with what's typed first, then names containing it.
    static func matches(for typed: String, in friends: [SplitFriend]) -> [SplitFriend] {
        guard !typed.isEmpty else { return friends }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let found = friends.filter { $0.name.range(of: typed, options: options) != nil }
        let starts = found.filter { $0.name.range(of: typed, options: options.union(.anchored)) != nil }
        return starts + found.filter { !starts.contains($0) }
    }

    static func newPersonTitle(for typed: String, friends: [SplitFriend], takenNames: Set<String>) -> String? {
        guard !typed.isEmpty else { return nil }
        let key = SplitFriend.key(typed)
        let exists = takenNames.contains(key) || friends.contains { $0.nameKey == key }
        return exists ? "Add a different “\(typed)”" : "Add “\(typed)”"
    }
}
