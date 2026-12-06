import SwiftUI

// Invite friends to a group with its link or a short code. The first time,
// this puts the group in your iCloud and shares it; after that everyone in
// it sees changes from everyone else.
struct InviteView: View {
    let groupID: UUID

    @Environment(SplitStore.self)
    private var store

    @Environment(SplitSync.self)
    private var sync

    @Environment(\.dismiss)
    private var dismiss

    @AppStorage(SplitStore.myNameKey)
    private var myName = ""

    @State private var info: SplitStore.CloudInfo?
    @State private var error: String?
    @State private var copied = false

    // Friends would see "Me", so ask for a real name first.
    private var needsName: Bool {
        guard let me = store.me(in: groupID), let member = ledger?.members[me] else { return false }
        let name = member.displayName.trimmingCharacters(in: .whitespaces)
        return name.isEmpty || name == "Me"
    }

    private var ledger: SplitLedger? { store.groups[groupID] }

    private var name: String {
        guard let ledger else { return "this group" }
        if store.isPair(ledger) {
            return ledger.other(than: store.me(in: groupID))?.displayName ?? "them"
        }
        return ledger.group?.name ?? "this group"
    }

    private var isPair: Bool { ledger.map(store.isPair) ?? false }

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "person.2.badge.plus")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text(isPair ? "Share splits with \(name)" : "Invite to \(name)")
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text("Friends with Centre see every expense here and can add their own. Changes show up for everyone straight away.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }

            if needsName {
                Section {
                    TextField("Your name", text: $myName)
                        .textContentType(.name)
                        .onSubmit(saveName)
                    Button("Continue", action: saveName)
                        .font(.body.weight(.semibold))
                        .disabled(myName.trimmingCharacters(in: .whitespaces).isEmpty)
                } header: {
                    Text("Your name")
                } footer: {
                    Text("Friends in the group see this name.")
                }
            } else if let info, let url = info.shareURL, let code = info.joinCode {
                Section {
                    VStack(spacing: 4) {
                        Text("Code")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(SplitCloud.display(code))
                            .font(.system(size: 40, weight: .bold).monospaced())
                            .textSelection(.enabled)
                            .accessibilityLabel(code.map(String.init).joined(separator: " "))
                        Text("In Centre: Split → Join with code")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                Section {
                    ShareLink(item: inviteText(url: url, code: code)) {
                        Label("Send invite", systemImage: "square.and.arrow.up")
                            .font(.body.weight(.semibold))
                    }
                    Button {
                        UIPasteboard.general.string = SplitCloud.display(code)
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy code", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.body.weight(.semibold))
                    }
                } footer: {
                    Text("The invite has the link and the code. Anyone with them can join, so send them only to people in the group.")
                }
            } else if let error {
                Section {
                    Text(error)
                        .foregroundStyle(.secondary)
                    Button("Try again") { Task { await load() } }
                        .font(.body.weight(.semibold))
                }
            } else {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Getting a link…")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Invite")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .task { if !needsName { await load() } }
    }

    private func saveName() {
        let name = myName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        store.setMyName(name, in: groupID)
        Task { await load() }
    }

    private func load() async {
        error = nil
        do {
            info = try await sync.share(groupID)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func inviteText(url: URL, code: String) -> String {
        let what = isPair ? "our splits" : name
        return "Join \(what) on Centre: \(url.absoluteString)\nOr in Centre, go to Split → Join with code and type \(SplitCloud.display(code))."
    }
}

// Join a friend's group with their 6-character code (K7Q-2MX).
struct JoinWithCodeView: View {
    @Environment(SplitSync.self)
    private var sync

    @Environment(\.dismiss)
    private var dismiss

    @State private var code = ""
    @State private var joining = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                TextField("K7Q-2MX", text: $code)
                    .font(.title2.monospaced().weight(.semibold))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.center)
                    .onSubmit(join)
                    .disabled(joining)
            } footer: {
                if let error {
                    Text(error)
                } else {
                    Text("Ask a friend for the code on their group's Invite page.")
                }
            }
        }
        .navigationTitle("Join with code")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                if joining {
                    ProgressView()
                } else {
                    Button("Join", action: join)
                        .buttonStyle(.glassProminent)
                        .disabled(SplitCloud.normalized(code) == nil)
                }
            }
        }
    }

    private func join() {
        guard SplitCloud.normalized(code) != nil, !joining else { return }
        joining = true
        error = nil
        Task {
            do {
                _ = try await sync.join(code: code)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            joining = false
        }
    }
}

// After joining: which member is you? Picking a guest keeps everything
// they were added to; otherwise you're added by name.
struct ClaimMemberView: View {
    let groupID: UUID
    var onDone: (() -> Void)?

    @Environment(SplitStore.self)
    private var store

    @Environment(SplitSync.self)
    private var sync

    @AppStorage(SplitStore.myNameKey)
    private var myName = ""

    @State private var addingMe = false
    @State private var busy = false

    private var ledger: SplitLedger? { store.groups[groupID] }

    // "Hotpot Friday", or "splits with Anvay" for a group of two.
    private var joinedName: String {
        guard let ledger else { return "the group" }
        if ledger.group?.isPair == true || ledger.members.count == 2,
           let host = ledger.members.values.first(where: { !$0.isGuest }) {
            return "splits with \(host.displayName)"
        }
        return ledger.group?.name ?? "the group"
    }

    private var guests: [SplitMember] {
        (store.groups[groupID]?.members.values ?? [:].values)
            .filter { !$0.isOnCentre }
            .sorted { $0.displayName < $1.displayName }
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    Text("Which one is you?")
                        .font(.title2.bold())
                    Text("You joined \(joinedName). Pick your name to keep what you were added to.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(guests) { member in
                    Button {
                        claim(member)
                    } label: {
                        HStack(spacing: 12) {
                            MemberAvatar(name: member.displayName, id: member.id, size: 34)
                            Text(member.displayName)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("That's me")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .disabled(busy)
                }
                Button {
                    addingMe = true
                } label: {
                    Label("I'm not on the list", systemImage: "plus")
                        .font(.body.weight(.semibold))
                }
                .disabled(busy)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Joined")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Your name", isPresented: $addingMe) {
            TextField("Name", text: $myName)
            Button("Cancel", role: .cancel) {}
            Button("Join") { joinAsNew() }
        } message: {
            Text("Friends in the group see this name.")
        }
    }

    private func claim(_ member: SplitMember) {
        busy = true
        Task {
            let id = await sync.myParticipantID()
            store.claim(member.id, participantID: id, in: groupID)
            if myName.trimmingCharacters(in: .whitespaces).isEmpty { myName = member.displayName }
            busy = false
            onDone?()
        }
    }

    private func joinAsNew() {
        let name = myName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        busy = true
        Task {
            let id = await sync.myParticipantID()
            store.join(as: name, participantID: id, in: groupID)
            busy = false
            onDone?()
        }
    }
}
