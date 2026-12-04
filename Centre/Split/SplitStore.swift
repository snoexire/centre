import Foundation
import Observation

// Keeps each group's change log in its own file on this iPhone, separate
// from personal spending. Phase 2 syncs these logs through CloudKit.
@Observable
@MainActor
final class SplitStore {
    static let myNameKey = "centre.split.myName"
    static let fpsKey = "centre.split.fps"

    private struct GroupFile: Codable {
        var me: UUID
        var changes: [SplitChange]
    }

    private(set) var groups: [UUID: SplitLedger] = [:]
    private(set) var myMemberID: [UUID: UUID] = [:]
    private(set) var lastError: String?

    private var logs: [UUID: [SplitChange]] = [:]
    private let folder: URL

    init(folder: URL = URL.applicationSupportDirectory.appending(path: "Split", directoryHint: .isDirectory)) {
        self.folder = folder
        load()
    }

    var sortedGroups: [SplitLedger] {
        groups.values
            .filter { $0.group?.archived == false }
            .sorted { ($0.group?.createdAt ?? .distantPast) > ($1.group?.createdAt ?? .distantPast) }
    }

    func me(in groupID: UUID) -> UUID? { myMemberID[groupID] }

    // MARK: - Changes

    @discardableResult
    func createGroup(name: String, myName: String, guests: [String]) -> UUID {
        let group = SplitGroup(name: name)
        let me = SplitMember(displayName: myName, isGuest: false)
        myMemberID[group.id] = me.id
        var changes = [
            SplitChange(groupID: group.id, kind: .groupCreated, author: me.id, group: group),
            SplitChange(groupID: group.id, kind: .memberAdded, author: me.id, member: me)
        ]
        changes += guests.map {
            SplitChange(groupID: group.id, kind: .memberAdded, author: me.id,
                        member: SplitMember(displayName: $0, isGuest: true))
        }
        append(changes, to: group.id)
        return group.id
    }

    func addGuest(named name: String, to groupID: UUID) {
        append([SplitChange(groupID: groupID, kind: .memberAdded, author: me(in: groupID),
                            member: SplitMember(displayName: name, isGuest: true))], to: groupID)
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
    }

    private func fileURL(_ groupID: UUID) -> URL {
        folder.appending(path: "\(groupID.uuidString).json")
    }

    private func persist(_ groupID: UUID) {
        guard let me = myMemberID[groupID] else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(GroupFile(me: me, changes: logs[groupID] ?? []))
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
                  let groupID = file.changes.first?.groupID else { continue }
            logs[groupID] = file.changes
            myMemberID[groupID] = file.me
            groups[groupID] = SplitLedger(changes: file.changes)
        }
    }

    // MARK: - Reminder message

    static func reminder(
        to debtor: String,
        amountCents: Int,
        group: String,
        defaults: UserDefaults = .standard
    ) -> String {
        var text = "Hi \(debtor), for \(group) you owe me \(hkd(amountCents))."
        if let fps = defaults.string(forKey: fpsKey)?.trimmingCharacters(in: .whitespaces), !fps.isEmpty {
            text += " You can pay me by FPS: \(fps)."
        }
        return text + " Thanks!"
    }
}
