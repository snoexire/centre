import Foundation
import SwiftUI
import UIKit

// Add people to a group with the people search: friends from your other
// groups, or someone new by name. Saved on Done. Friends on Centre get the
// group shared with them automatically.
struct AddPeopleView: View {
    let groupID: UUID

    @Environment(SplitStore.self)
    private var store

    @Environment(\.dismiss)
    private var dismiss

    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var adding: [SplitFriend] = []
    @State private var inviting = false
    @State private var copiedAt: Date?

    private var ledger: SplitLedger? { store.groups[groupID] }
    private var groupName: String { ledger?.group?.name ?? "this group" }

    // Names already in this group or about to be added.
    private var takenNames: Set<String> {
        Set((ledger?.members.values.map(\.displayName) ?? []).map(SplitFriend.key))
            .union(adding.map(\.nameKey))
    }

    // Friends not in this group yet.
    private var available: [SplitFriend] {
        let ids = Set(ledger?.members.values.compactMap(\.participantID) ?? [])
        return store.friends(except: groupID).filter { friend in
            !adding.contains { $0.id == friend.id }
                && !(friend.participantID.map(ids.contains) ?? false)
                && !takenNames.contains(friend.nameKey)
        }
    }

    var body: some View {
        List {
            Section {
                inviteCard
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            if !adding.isEmpty {
                Section {
                    ForEach(adding) { person in
                        HStack(spacing: 12) {
                            MemberAvatar(name: person.name, id: person.memberID, size: 34)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(person.name).font(.body.weight(.semibold))
                                Text(person.summary).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            // Word and colour, as on the board.
                            Label("Added", systemImage: "checkmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.centreGreen)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .onDelete { adding.remove(atOffsets: $0) }
                } header: {
                    Text("Adding")
                } footer: {
                    Text("Friends on Centre see the group in their own Centre straight away. Anyone else can join later and tap \"That's me\" on their name.")
                }
            }

            PeopleSearch(title: "Add people", friends: available, takenNames: takenNames) {
                adding.append($0)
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
        let code = store.cloud[groupID]?.joinCode
        return Button {
            inviting = true
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    IconBadge(systemName: "person.2.badge.plus", tint: .primary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Invite with a link or code")
                            .font(.headline)
                        Text("Friends with Centre join \(Text(groupName).bold()) and see every change straight away.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                if let code {
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading))
                        : AnyLayout(HStackLayout())
                    layout {
                        Text("Code")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(SplitCloud.display(code))
                            .font(.title2.monospaced().weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .accessibilityLabel(code.map(String.init).joined(separator: " "))
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                        // Reserve space for the separate button over the card.
                        copyLabel.hidden()
                    }
                }
            }
            .foregroundStyle(.primary)
            .centreCard()
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomTrailing) {
            if let code {
                Button {
                    UIPasteboard.general.string = SplitCloud.display(code)
                    copiedAt = .now
                } label: {
                    copyLabel
                }
                .buttonStyle(.plain)
                .padding(16)
                .task(id: copiedAt) {
                    guard copiedAt != nil else { return }
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled else { return }
                    copiedAt = nil
                }
            }
        }
    }

    private var copyLabel: some View {
        Text(copiedAt == nil ? "Copy" : "Copied")
            .font(.subheadline.weight(.semibold))
            .fixedSize()
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(.quaternary, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }

    private func done() {
        for person in adding {
            store.add(person, to: groupID)
        }
        dismiss()
    }
}
