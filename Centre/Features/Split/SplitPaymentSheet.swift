import SwiftUI
import SwiftData

// Swipe → Split: the payment at the top, then who it's split with, a
// group or one person. Picking one opens Add expense filled in from the
// payment (name, amount, date, you paid). The payment itself stays in your
// spending and is never shared.
struct SplitPaymentSheet: View {
    let expense: CentreExpense

    @Environment(SplitStore.self)
    private var store

    @Environment(\.modelContext)
    private var context

    @Environment(\.dismiss)
    private var dismiss

    @AppStorage(SplitStore.myNameKey)
    private var myName = ""

    enum Mode: Hashable { case group, person }

    @State private var mode = Mode.group
    @State private var creatingGroup = false
    @State private var addingPerson = false
    @State private var newPersonName = ""
    @State private var path: [UUID] = []
    // A group of just you and one person, made for this split. Put away
    // again if you go back without saving.
    @State private var newPairGroup: UUID?
    // Set after saving when people in the split aren't on Centre.
    @State private var letKnow: LetKnow?

    struct LetKnow {
        let groupID: UUID
        let title: String
        let groupName: String?
        let people: [LetThemKnowView.Person]
    }

    // The group expense made from this payment, if it still exists.
    private var linked: (groupID: UUID, expense: SplitExpense)? {
        guard let groupText = expense.splitGroupID,
              let expenseText = expense.splitExpenseID,
              let groupID = UUID(uuidString: groupText),
              let expenseID = UUID(uuidString: expenseText),
              let shared = store.groups[groupID]?.expenses[expenseID],
              !shared.deleted else {
            return nil
        }
        return (groupID, shared)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let letKnow {
                    LetThemKnowView(
                        title: letKnow.title,
                        groupName: letKnow.groupName,
                        people: letKnow.people,
                        groupID: letKnow.groupID,
                        onDone: { dismiss() }
                    )
                } else if let linked {
                    AddSplitExpenseView(
                        groupID: linked.groupID,
                        editing: linked.expense,
                        onSaved: { _ in dismiss() }
                    )
                } else {
                    chooser
                }
            }
            .navigationDestination(for: UUID.self) { groupID in
                AddSplitExpenseView(
                    groupID: groupID,
                    prefill: SplitPrefill(expense: expense),
                    onSaved: { saved in link(saved, groupID: groupID) }
                )
            }
        }
        .onChange(of: path) {
            guard path.isEmpty, let groupID = newPairGroup else { return }
            newPairGroup = nil
            if store.groups[groupID]?.activeExpenses.isEmpty == true {
                store.archive(groupID)
            }
        }
        .sheet(isPresented: $creatingGroup) {
            NavigationStack {
                NewGroupView(onCreated: { path.append($0) })
            }
        }
        .alert("Add someone", isPresented: $addingPerson) {
            TextField("Their name", text: $newPersonName)
            Button("Cancel", role: .cancel) { newPersonName = "" }
            Button("Next") {
                let name = newPersonName
                newPersonName = ""
                splitWith(name)
            }
        }
    }

    // MARK: Chooser

    private var chooser: some View {
        List {
            Section {
                VStack(spacing: 2) {
                    Text(Self.whenText(
                        place: ExpensePlaceAnnotation.displayText(in: expense.merchant),
                        date: expense.date
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    Text(hkd(expense.amountInCents))
                        .font(.system(size: 40, weight: .bold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text("Who are you splitting it with?")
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
            withAnimation(.snappy) { mode = value }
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

    // Your groups, the most recently used first, then New group.
    private var groupsSection: some View {
        Section {
            ForEach(Self.recentGroups(in: store), id: \.group?.id) { ledger in
                if let group = ledger.group {
                    NavigationLink(value: group.id) {
                        HStack(spacing: 12) {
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

    // People from your groups, then Add someone.
    private var peopleSection: some View {
        Section {
            ForEach(AddPeopleView.friends(of: UUID(), in: store)) { friend in
                Button {
                    splitWith(friend.name)
                } label: {
                    HStack(spacing: 12) {
                        MemberAvatar(name: friend.name, id: friend.id, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(friend.name)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                            personDetail(friend)
                                .font(.footnote)
                                .monospacedDigit()
                        }
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Button {
                addingPerson = true
            } label: {
                Label("Add someone", systemImage: "plus")
                    .font(.body.weight(.semibold))
            }
        } header: {
            Text("Your friends")
        }
    }

    // "Not on Centre · owes you HK$40.00", or the group they're from.
    private func personDetail(_ friend: AddPeopleView.Friend) -> Text {
        var parts: [Text] = []
        if !friend.isOnCentre {
            parts.append(Text("Not on Centre").foregroundStyle(.secondary))
        }
        if let pair = Self.pairGroup(with: friend.name, in: store),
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

    // MARK: Actions

    // Splitting with one person uses the two of you's own group, made the
    // first time.
    private func splitWith(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let existing = Self.pairGroup(with: trimmed, in: store) {
            path.append(existing)
            return
        }
        let groupID = store.createGroup(
            name: trimmed,
            myName: myName.trimmingCharacters(in: .whitespaces).isEmpty ? "Me" : myName,
            guests: [trimmed],
            pair: true
        )
        newPairGroup = groupID
        path.append(groupID)
    }

    private func link(_ saved: SplitExpense, groupID: UUID) {
        expense.splitGroupID = groupID.uuidString
        expense.splitExpenseID = saved.id.uuidString
        try? context.save()
        if let next = Self.letKnow(about: saved, groupID: groupID, in: store) {
            path = []
            letKnow = next
        } else {
            dismiss()
        }
    }

    // People in the split who aren't on Centre, with what each owes you.
    static func letKnow(about saved: SplitExpense, groupID: UUID, in store: SplitStore) -> LetKnow? {
        guard let ledger = store.groups[groupID], let me = store.me(in: groupID) else { return nil }
        let owed = ((try? SplitEngine.owedInGroup(by: saved)) ?? nil) ?? [:]
        let people = ledger.members.values
            .filter { member in
                member.id != me && !member.isOnCentre && saved.shares.contains { $0.memberID == member.id }
            }
            .sorted { $0.displayName < $1.displayName }
            .map { member in
                LetThemKnowView.Person(id: member.id, name: member.displayName,
                                       owesCents: saved.paidBy == me ? (owed[member.id] ?? 0) : 0)
            }
        guard !people.isEmpty else { return nil }
        return LetKnow(groupID: groupID, title: saved.title, groupName: saved.title, people: people)
    }

    // MARK: Helpers

    // When the group was last used: its newest expense, or when it was made.
    static func lastUsed(_ ledger: SplitLedger) -> Date {
        let made = ledger.group?.createdAt ?? .distantPast
        guard let newest = ledger.activeExpenses.first?.date else { return made }
        return max(newest, made)
    }

    static func recentGroups(in store: SplitStore) -> [SplitLedger] {
        store.sortedRealGroups.sorted { lastUsed($0) > lastUsed($1) }
    }

    // An existing group of just you and this person, if there is one.
    static func pairGroup(with name: String, in store: SplitStore) -> UUID? {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        return store.sortedPairs.sorted { lastUsed($0) > lastUsed($1) }.first { ledger in
            guard let group = ledger.group else { return false }
            let name = ledger.other(than: store.me(in: group.id))?.displayName ?? ""
            return name.trimmingCharacters(in: .whitespaces).lowercased() == key
        }?.group?.id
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

    // "Hotpot King · Today 20:14"
    static func whenText(place: String, date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        let day: String
        if calendar.isDate(date, inSameDayAs: now) {
            day = "Today"
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
                  calendar.isDate(date, inSameDayAs: yesterday) {
            day = "Yesterday"
        } else {
            day = date.formatted(.dateTime.day().month(.abbreviated))
        }
        return "\(place) · \(day) \(time)"
    }
}

// Your share and what's owed back, for a payment that was split.
struct SplitSummary {
    let groupName: String
    let myShareCents: Int
    let owedBackCents: Int

    @MainActor
    init?(expense: CentreExpense, store: SplitStore) {
        guard let groupText = expense.splitGroupID,
              let expenseText = expense.splitExpenseID,
              let groupID = UUID(uuidString: groupText),
              let expenseID = UUID(uuidString: expenseText),
              let ledger = store.groups[groupID],
              let shared = ledger.expenses[expenseID],
              !shared.deleted,
              let me = store.me(in: groupID),
              let owed = (try? SplitEngine.owedInGroup(by: shared)) ?? nil,
              let total = shared.amountInGroup else {
            return nil
        }
        groupName = ledger.group?.name ?? "Group"
        myShareCents = owed[me] ?? 0
        owedBackCents = shared.paidBy == me ? total - myShareCents : 0
    }
}
