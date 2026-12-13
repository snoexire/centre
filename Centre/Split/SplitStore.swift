import Foundation
import Observation

// Keeps each group's change log in its own file on this iPhone, separate
// from personal spending. Phase 2 syncs these logs through CloudKit.
@Observable
@MainActor
final class SplitStore {
    static let myNameKey = "centre.split.myName"
    static let fpsKey = "centre.split.fps"

    // Where a shared group lives in iCloud. Hosted groups are in your own
    // iCloud and shared with a link; joined ones are in a friend's.
    nonisolated struct CloudInfo: Codable, Equatable {
        enum Scope: String, Codable { case hosted, joined }
        var scope: Scope
        // The host's iCloud user, for joined groups.
        var ownerName: String?
        var shareURL: URL?
        var joinCode: String?
        // Friends on Centre this group was shared with automatically.
        var invited: [String]? = nil
        // When this phone found a joined group's home in iCloud gone (its
        // host left or ran out of storage). Cleared once it's re-hosted.
        var lostAt: Date? = nil
    }

    private struct GroupFile: Codable {
        var groupID: UUID?
        // Nil after joining until you pick which member is you.
        var me: UUID?
        var changes: [SplitChange]
        var cloud: CloudInfo?
        // Left on this phone only; a shared group carries on for others.
        var left: Bool?
        // Guest ID → accounts ruled out on this phone. Never part of the log.
        var dismissedLinks: [UUID: Set<String>]?
    }

    private(set) var groups: [UUID: SplitLedger] = [:]
    private(set) var myMemberID: [UUID: UUID] = [:]
    private(set) var cloud: [UUID: CloudInfo] = [:]
    private(set) var leftGroups: Set<UUID> = []
    private(set) var dismissedLinks: [UUID: Set<String>] = [:]
    private(set) var lastError: String?
    // Group files on this iPhone that couldn't be read (damaged, or from a
    // newer Centre). They're left as they are, never overwritten.
    private(set) var unreadableFiles = 0

    // Called with every change made on this phone, so sync can send it.
    var onAppend: ((_ changes: [SplitChange], _ groupID: UUID) -> Void)?

    private var logs: [UUID: [SplitChange]] = [:]
    private let folder: URL

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "Split", directoryHint: .isDirectory)) {
        self.folder = folder
        load()
    }

    var sortedGroups: [SplitLedger] {
        groups.values
            .filter { $0.group.map { !$0.archived && !leftGroups.contains($0.id) } ?? false }
            .sorted { ($0.group?.createdAt ?? .distantPast) > ($1.group?.createdAt ?? .distantPast) }
    }

    func me(in groupID: UUID) -> UUID? { myMemberID[groupID] }

    func isPair(_ ledger: SplitLedger) -> Bool {
        ledger.isPair(me: ledger.group.flatMap { me(in: $0.id) })
    }

    // Splits with one person, shown under People.
    var sortedPairs: [SplitLedger] { sortedGroups.filter(isPair) }

    // Groups of three or more, or made with New Group.
    var sortedRealGroups: [SplitLedger] { sortedGroups.filter { !isPair($0) } }

    // MARK: - Changes

    @discardableResult
    func createGroup(name: String, myName: String, guests: [String], friends: [SplitFriend] = [],
                     pair: Bool = false) -> UUID {
        let group = SplitGroup(name: name, isPair: pair)
        let me = SplitMember(displayName: myName, isGuest: false, college: Self.myCollege, photo: ProfilePhoto.data)
        myMemberID[group.id] = me.id
        let members = friends.map(member(for:))
            + guests.map { SplitMember(displayName: $0, isGuest: true) }
        append([
            SplitChange(groupID: group.id, kind: .groupCreated, author: me.id, group: group),
            SplitChange(groupID: group.id, kind: .memberAdded, author: me.id, member: me)
        ] + members.map {
            SplitChange(groupID: group.id, kind: .memberAdded, author: me.id, member: $0)
        }, to: group.id)
        return group.id
    }

    func addGuest(named name: String, to groupID: UUID) {
        append([SplitChange(groupID: groupID, kind: .memberAdded, author: me(in: groupID),
                            member: SplitMember(displayName: name, isGuest: true))], to: groupID)
    }

    func add(_ friend: SplitFriend, to groupID: UUID) {
        append([SplitChange(groupID: groupID, kind: .memberAdded, author: me(in: groupID),
                            member: member(for: friend))], to: groupID)
    }

    // A guest turns out to be a friend on Centre: the group can now be
    // shared with them, and their Centre picks this member as them.
    func link(_ memberID: UUID, to participantID: String, in groupID: UUID) {
        guard var member = groups[groupID]?.members[memberID],
              member.participantID == nil, memberID != me(in: groupID) else { return }
        member.participantID = participantID
        member.isGuest = false
        append([SplitChange(groupID: groupID, kind: .memberClaimed, author: me(in: groupID), member: member)],
               to: groupID)
    }

    func dismissLink(_ guest: GuestLinkCandidate, to participantID: String) {
        dismissedLinks[guest.id, default: []].insert(participantID)
        persist(guest.group.id)
    }

    func save(_ expense: SplitExpense, in groupID: UUID) {
        var expense = expense
        expense.editedAt = Date()
        let isNew = groups[groupID]?.expenses[expense.id] == nil
        append([SplitChange(groupID: groupID, kind: isNew ? .expenseAdded : .expenseEdited,
                            author: me(in: groupID), expense: expense)], to: groupID)
    }

    func delete(_ expense: SplitExpense, in groupID: UUID) {
        var expense = expense
        expense.deleted = true
        expense.editedAt = Date()
        append([SplitChange(groupID: groupID, kind: .expenseDeleted, author: me(in: groupID),
                            expense: expense)], to: groupID)
    }

    func recordPayment(from: UUID, to: UUID, amountCents: Int, in groupID: UUID) {
        append([SplitChange(groupID: groupID, kind: .paymentRecorded, author: me(in: groupID),
                            payment: SplitPayment(from: from, to: to, amountCents: amountCents))], to: groupID)
    }

    // Foreign expenses saved offline get their estimate once rates load.
    func fillMissingEstimates() async {
        for (groupID, ledger) in groups {
            let groupCurrency = ledger.group?.currency ?? "HKD"
            for expense in ledger.activeExpenses where expense.currency != nil && expense.groupAmountCents == nil {
                guard let currency = expense.currency,
                      let rate = try? await ExchangeRates.shared.rate(from: currency, to: groupCurrency, on: expense.date)
                else { continue }
                var updated = expense
                updated.groupAmountCents = Money.convert(expense.amountCents, from: currency, to: groupCurrency, rate: rate)
                save(updated, in: groupID)
            }
        }
    }

    func rename(_ groupID: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var group = groups[groupID]?.group else { return }
        group.name = String(trimmed.prefix(60))
        append([SplitChange(groupID: groupID, kind: .groupRenamed, author: me(in: groupID),
                            group: group)], to: groupID)
    }

    // Nothing owed either way for you, so the group or personal split can
    // be left or deleted.
    func isSettled(_ groupID: UUID) -> Bool {
        guard let ledger = groups[groupID], let me = me(in: groupID) else { return false }
        return (ledger.balances[me] ?? 0) == 0
    }

    // Leave a group you're settled up in. Split is on this iPhone only for
    // now, so leaving hides the group here (its file is kept); with iCloud
    // sharing the group will carry on for everyone else.
    func leave(_ groupID: UUID) {
        guard let ledger = groups[groupID], let me = me(in: groupID),
              (ledger.balances[me] ?? 0) == 0 else { return }
        if cloud[groupID] != nil {
            leftGroups.insert(groupID)
            persist(groupID)
        } else {
            archive(groupID)
        }
    }

    func archive(_ groupID: UUID) {
        guard var group = groups[groupID]?.group else { return }
        group.archived = true
        append([SplitChange(groupID: groupID, kind: .groupArchived, author: me(in: groupID),
                            group: group)], to: groupID)
    }

    // MARK: - Files

    private func append(_ changes: [SplitChange], to groupID: UUID) {
        logs[groupID, default: []] += changes
        groups[groupID] = SplitLedger(changes: logs[groupID] ?? [])
        persist(groupID)
        onAppend?(changes, groupID)
    }

    // MARK: - Sharing

    func changes(in groupID: UUID) -> [SplitChange] { logs[groupID] ?? [] }

    func setCloud(_ info: CloudInfo, for groupID: UUID) {
        cloud[groupID] = info
        persist(groupID)
    }

    // Changes from other phones. Ones already here are skipped, so the same
    // change arriving twice is harmless. Returns how many were new.
    @discardableResult
    func mergeRemote(_ incoming: [SplitChange], in groupID: UUID) -> Int {
        let known = Set((logs[groupID] ?? []).map(\.id))
        var seen = Set<UUID>()
        let new = incoming.filter { !known.contains($0.id) && seen.insert($0.id).inserted }
        guard !new.isEmpty else { return 0 }
        logs[groupID, default: []] += new
        groups[groupID] = SplitLedger(changes: logs[groupID] ?? [])
        persist(groupID)
        return new.count
    }

    // Your name in a group, e.g. before inviting friends to a group you
    // made as "Me".
    func setMyName(_ name: String, in groupID: UUID) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let me = me(in: groupID),
              var member = groups[groupID]?.members[me] else { return }
        member.displayName = String(trimmed.prefix(40))
        append([SplitChange(groupID: groupID, kind: .memberClaimed, author: me, member: member)], to: groupID)
    }

    // A friend added you to their group by your hidden ID: that member is you.
    func setMe(_ memberID: UUID, in groupID: UUID) {
        guard groups[groupID]?.members[memberID] != nil else { return }
        myMemberID[groupID] = memberID
        persist(groupID)
    }

    // Anyone in a group can rename anyone in it: two people with the same
    // name, a typo, or a nickname everyone uses.
    func rename(member memberID: UUID, to name: String, in groupID: UUID) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var member = groups[groupID]?.members[memberID],
              member.displayName != trimmed else { return }
        member.displayName = String(trimmed.prefix(40))
        append([SplitChange(groupID: groupID, kind: .memberRenamed, author: me(in: groupID), member: member)],
               to: groupID)
    }

    // A guest turns out to be someone already in the group (they joined
    // under another name): their expenses and payments become that
    // person's, for everyone in the group.
    func merge(_ guestID: UUID, into memberID: UUID, in groupID: UUID) {
        guard guestID != memberID, var guest = groups[groupID]?.members[guestID],
              guest.isGuest, guest.participantID == nil,
              groups[groupID]?.members[memberID] != nil else { return }
        guest.mergedInto = memberID
        append([SplitChange(groupID: groupID, kind: .memberMerged, author: me(in: groupID), member: guest)],
               to: groupID)
    }

    // Your new profile photo (or none) for everyone in your groups.
    func setMyPhoto(_ photo: Data?) {
        for groupID in groups.keys where !leftGroups.contains(groupID) {
            guard let me = me(in: groupID), var member = groups[groupID]?.members[me],
                  member.photo != photo else { continue }
            member.photo = photo
            append([SplitChange(groupID: groupID, kind: .memberPhoto, author: me, member: member)], to: groupID)
        }
    }

    // Your college from setup, shown next to your name in groups.
    static var myCollege: String? {
        HomeCollege.current?.rawValue
    }

    // After joining a group: you're added as yourself, with your name from
    // setup. If a guest was you, anyone in the group can merge them.
    func join(as name: String, participantID: String, in groupID: UUID) {
        let me = SplitMember(displayName: String(name.prefix(40)), isGuest: false, participantID: participantID,
                             college: Self.myCollege, photo: ProfilePhoto.data)
        myMemberID[groupID] = me.id
        append([SplitChange(groupID: groupID, kind: .memberAdded, author: me.id, member: me)], to: groupID)
    }


    private func fileURL(_ groupID: UUID) -> URL {
        folder.appending(path: "\(groupID.uuidString).json")
    }

    private func persist(_ groupID: UUID) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let dismissed = dismissedLinks.filter { groups[groupID]?.members[$0.key] != nil }
            let data = try JSONEncoder().encode(GroupFile(
                groupID: groupID, me: myMemberID[groupID], changes: logs[groupID] ?? [], cloud: cloud[groupID],
                left: leftGroups.contains(groupID) ? true : nil,
                dismissedLinks: dismissed.isEmpty ? nil : dismissed
            ))
            try data.write(to: fileURL(groupID), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            lastError = nil
        } catch {
            lastError = "Split couldn't be saved: \(error.localizedDescription)"
        }
    }

    private func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let file = try? JSONDecoder().decode(GroupFile.self, from: data),
                  let groupID = file.groupID ?? file.changes.first?.groupID else {
                unreadableFiles += 1
                continue
            }
            logs[groupID] = file.changes
            myMemberID[groupID] = file.me
            cloud[groupID] = file.cloud
            if file.left == true { leftGroups.insert(groupID) }
            dismissedLinks.merge(file.dismissedLinks ?? [:]) { $0.union($1) }
            groups[groupID] = SplitLedger(changes: file.changes)
        }
    }

    func clearError() { lastError = nil }

    // MARK: - Reminder message

    // "Hi Bo, for Hotpot King you owe me HK$320.00." With no `group`
    // (a split with just them), "Hi Bo, you owe me HK$320.00."
    static func reminder(
        to debtor: String,
        amountCents: Int,
        group: String?,
        defaults: UserDefaults = .standard
    ) -> String {
        var text = "Hi \(debtor), "
        if let group, !group.isEmpty { text += "for \(group) " }
        text += "you owe me \(hkd(amountCents))."
        if let fps = defaults.string(forKey: fpsKey)?.trimmingCharacters(in: .whitespaces), !fps.isEmpty {
            text += " You can pay me by FPS: \(fps)."
        }
        return text + " Thanks!"
    }

    // Where friends get Centre. Set once there's a public TestFlight or
    // App Store link; until then the invite asks them to ask you for one.
    nonisolated static let appLink: URL? = nil

    static func invite(to name: String, link: URL? = appLink) -> String {
        var text = "Hi \(name), I'm using Centre to split what we spend."
        if let link {
            text += " Get it here to see our splits and add your own: \(link.absoluteString)"
        } else {
            text += " Ask me for an invite to get it, then you can see our splits and add your own."
        }
        return text
    }
}
