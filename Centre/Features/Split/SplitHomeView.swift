import Foundation
import SwiftUI

// The Split tab: where you stand overall, then each group.
struct SplitHomeView: View {
    @Environment(SplitStore.self)
    private var store

    @Environment(SplitSync.self)
    private var sync

    @State private var creatingGroup = false
    @State private var openedPair: UUID?
    @State private var joining = false
    // A settled group or personal split swiped to leave or delete.
    @State private var leaving: UUID?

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
                        Button("New Split") { creatingGroup = true }
                            .buttonStyle(.centrePrimaryCompact)
                    }
                } else {
                    list
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Split")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        FriendsView()
                    } label: {
                        Label("Friends", systemImage: "person.2")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Join with code") { joining = true }
                        .fontWeight(.semibold)
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New Split", systemImage: "plus") { creatingGroup = true }
                        .buttonStyle(.glassProminent)
                }
            }
            .navigationDestination(item: $openedPair) { GroupDetailView(groupID: $0) }
            .sheet(isPresented: $creatingGroup) {
                NavigationStack {
                    NewGroupView { id in
                        if let ledger = store.groups[id], store.isPair(ledger) {
                            openedPair = id
                        }
                    }
                }
            }
            .sheet(isPresented: $joining) {
                NavigationStack { JoinWithCodeView() }
            }
            .task { await store.fillMissingEstimates() }
            .task { await sync.keepFresh() }
        }
    }

    // Something went wrong that people should know about: a group that
    // can't be opened, or saving or syncing that failed.
    private var problem: String? {
        if let error = store.lastError ?? sync.lastError { return error }
        switch store.unreadableFiles {
        case 0: return nil
        case 1: return "One group couldn't be opened. It's kept on this iPhone; updating Centre may fix it."
        default: return "\(store.unreadableFiles) groups couldn't be opened. They're kept on this iPhone; updating Centre may fix them."
        }
    }

    private var list: some View {
        List {
            if let problem {
                Section {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text(problem)
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if store.lastError != nil || sync.lastError != nil {
                            Button("OK") {
                                store.clearError()
                                sync.clearError()
                            }
                            .font(.subheadline.weight(.semibold))
                        }
                    }
                }
            }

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
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if store.isSettled(group.id) {
                                    Button("Delete", systemImage: "trash", role: .destructive) { leaving = group.id }
                                }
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
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if store.isSettled(group.id) {
                                    Button("Leave", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                                        leaving = group.id
                                    }
                                }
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
        .alert(
            leavingTitle, isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }),
            presenting: leaving
        ) { id in
            Button("Cancel", role: .cancel) {}
            Button(leavingIsPair ? "Delete split" : "Leave group", role: .destructive) { store.leave(id) }
        } message: { _ in
            Text(leavingIsPair
                 ? "You're settled up. It's removed from your list on this iPhone."
                 : "You're settled up, so you can leave. The group carries on for everyone else.")
        }
    }

    private var leavingIsPair: Bool {
        leaving.flatMap { store.groups[$0] }.map { store.isPair($0) } ?? false
    }

    private var leavingTitle: String {
        guard let id = leaving, let ledger = store.groups[id] else { return "" }
        if store.isPair(ledger) {
            let other = ledger.other(than: store.me(in: id))?.displayName ?? ledger.group?.name ?? "them"
            return "Delete your split with \(other)?"
        }
        return "Leave \(ledger.group?.name ?? "this group")?"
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
                MemberAvatar(name: other.displayName, id: other.id, size: 40, photo: other.photo)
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

nonisolated enum NewSplitMode {
    case empty
    case personal(SplitFriend)
    case group([SplitFriend])

    init(people: [SplitFriend]) {
        guard let first = people.first else {
            self = .empty
            return
        }
        self = people.count == 1 ? .personal(first) : .group(people)
    }

    var title: String {
        switch self {
        case .empty: "New Split"
        case .personal(let person): "Split with \(person.firstName)"
        case .group: "New Group"
        }
    }

    var buttonLabel: String {
        if case .personal = self { return "Start" }
        return "Create"
    }

    var showsNameField: Bool {
        if case .group = self { return true }
        return false
    }

    var isEnabled: Bool {
        if case .empty = self { return false }
        return true
    }

    var footer: String? {
        switch self {
        case .personal(let person) where person.isOnCentre:
            "Friends on Centre see the split in their own Centre straight away."
        case .group(let people) where people.contains(where: \.isOnCentre):
            "Friends on Centre see the group in their own Centre straight away."
        default:
            nil
        }
    }
}

struct NewGroupView: View {
    @Environment(SplitStore.self)
    private var store

    @Environment(\.dismiss)
    private var dismiss

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    // Your name from setup; change it in Control panel › Split profile.
    @AppStorage(SplitStore.myNameKey)
    private var myName = ""

    // Also called when Start reuses an existing personal split.
    var onCreated: ((UUID) -> Void)?

    @State private var name = ""
    @State private var people: [SplitFriend] = []
    @State private var myAvatarID = UUID()

    private var you: String {
        let trimmed = myName.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Me" : trimmed
    }

    private var mode: NewSplitMode { NewSplitMode(people: people) }

    var body: some View {
        Form {
            if mode.showsNameField {
                Section("Group") {
                    TextField("Name, like Hotpot Friday", text: $name)
                }
            }
            Section {
                MemberLine(name: you, id: myAvatarID, detail: "You")
                ForEach(people) { person in
                    MemberLine(name: person.name, id: person.memberID, detail: person.summary) {
                        people.removeAll { $0.id == person.id }
                    }
                }
                .onDelete { people.remove(atOffsets: $0) }
            } header: {
                Text("People")
            } footer: {
                if let footer = mode.footer { Text(footer) }
            }
            PeopleSearch(
                title: "Add people",
                friends: store.friends().filter { friend in !people.contains { $0.id == friend.id } },
                takenNames: Set(people.map(\.nameKey)),
                onPick: { people.append($0) }
            )
        }
        .animation(reduceMotion ? nil : .default, value: mode.showsNameField)
        .animation(reduceMotion ? nil : .default, value: people.map(\.id))
        .navigationTitle(mode.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(mode.buttonLabel, action: create)
                    .buttonStyle(.glassProminent)
                    .disabled(!mode.isEnabled)
            }
        }
    }

    private func create() {
        let groupID: UUID
        switch mode {
        case .empty:
            return
        case .personal(let person):
            groupID = store.personalSplit(with: person, myName: you)
        case .group(let members):
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            groupID = store.createGroup(
                name: trimmed.isEmpty ? members.map(\.firstName).joined(separator: ", ") : trimmed,
                myName: you,
                guests: [],
                friends: members
            )
        }
        dismiss()
        onCreated?(groupID)
    }

    private struct MemberLine: View {
        let name: String
        let id: UUID
        let detail: String
        // Shows a remove button when set; not for your own row.
        var onRemove: (() -> Void)? = nil

        var body: some View {
            HStack(spacing: 12) {
                MemberAvatar(name: name, id: id, size: 30)
                Text(name)
                Spacer()
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let onRemove {
                    Button("Remove \(name)", systemImage: "minus.circle.fill", action: onRemove)
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .buttonStyle(.borderless)
                }
            }
        }
    }
}
