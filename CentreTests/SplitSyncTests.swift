import CloudKit
import Foundation
import Testing
@testable import Centre

@Suite("Split sharing")
@MainActor
struct SplitSyncTests {
    private func tempStore() -> (SplitStore, URL) {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        return (SplitStore(folder: folder), folder)
    }

    @Test("A change goes into a CloudKit record and comes back the same")
    func recordRoundTrip() throws {
        let groupID = UUID()
        let change = SplitChange(groupID: groupID, kind: .memberAdded,
                                 member: SplitMember(displayName: "Bo", isGuest: true))
        let zone = CKRecordZone.ID(zoneName: SplitCloud.zoneName(groupID), ownerName: CKCurrentUserDefaultName)
        let record = try SplitCloud.record(for: change, zoneID: zone)
        #expect(record.recordID.recordName == change.id.uuidString)
        #expect(SplitCloud.change(from: record) == change)
        #expect(SplitCloud.groupID(zoneName: zone.zoneName) == groupID)
        #expect(SplitCloud.groupID(zoneName: "Other") == nil)
    }

    @Test("A record is refused if it is too big or isn't the change it claims to be")
    func recordChecks() throws {
        let groupID = UUID()
        let change = SplitChange(groupID: groupID, kind: .memberAdded,
                                 member: SplitMember(displayName: "Bo", isGuest: true))
        let zone = CKRecordZone.ID(zoneName: SplitCloud.zoneName(groupID), ownerName: CKCurrentUserDefaultName)

        // Stored under another change's name.
        let renamed = try SplitCloud.record(for: change, zoneID: zone)
        let wrongName = CKRecord(recordType: SplitCloud.changeType,
                                 recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: zone))
        wrongName["payload"] = renamed["payload"]
        #expect(SplitCloud.change(from: wrongName) == nil)

        // In another group's zone.
        let otherZone = CKRecordZone.ID(zoneName: SplitCloud.zoneName(UUID()), ownerName: CKCurrentUserDefaultName)
        #expect(SplitCloud.change(from: try SplitCloud.record(for: change, zoneID: otherZone)) == nil)

        // Oversized.
        let huge = try SplitCloud.record(for: change, zoneID: zone)
        huge["payload"] = Data(count: SplitCloud.maxPayloadBytes + 1) as NSData
        #expect(SplitCloud.change(from: huge) == nil)
    }

    @Test("A change can't replace the group with another one")
    func groupIDMustMatch() {
        let group = SplitGroup(name: "Hall")
        var impostor = SplitGroup(name: "Not Hall")
        impostor.archived = true
        let ledger = SplitLedger(changes: [
            SplitChange(groupID: group.id, kind: .groupCreated, group: group),
            SplitChange(groupID: group.id, kind: .groupArchived, at: Date().addingTimeInterval(1), group: impostor)
        ])
        #expect(ledger.group == group)
    }

    @Test("Join codes: six clear characters, typed any way")
    func codes() {
        let code = SplitCloud.newCode()
        #expect(code.count == 6)
        #expect(code.allSatisfy(SplitCloud.codeAlphabet.contains))
        #expect(SplitCloud.display("K7Q2MX") == "K7Q-2MX")
        #expect(SplitCloud.normalized(" k7q-2mx ") == "K7Q2MX")
        #expect(SplitCloud.normalized("K7Q2M") == nil)
        #expect(SplitCloud.normalized("K7Q2M0") == nil) // 0 isn't used
    }

    @Test("Changes from other phones merge once, in any order")
    func mergeRemote() throws {
        let (store, folder) = tempStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let groupID = store.createGroup(name: "Hall", myName: "Me", guests: ["Bo"])
        let me = try #require(store.me(in: groupID))
        let members = try #require(store.groups[groupID]?.members.keys)
        let expense = SplitExpense(title: "Pizza", amountCents: 20_000, paidBy: me, splitType: .equal,
                                   shares: members.map { SplitShare(memberID: $0, value: 1) })
        let added = SplitChange(groupID: groupID, kind: .expenseAdded, author: me, at: Date(), expense: expense)
        var edited = expense
        edited.amountCents = 30_000
        edited.editedAt = Date().addingTimeInterval(60)
        let edit = SplitChange(groupID: groupID, kind: .expenseEdited, author: me,
                               at: Date().addingTimeInterval(60), expense: edited)

        #expect(store.mergeRemote([edit, added], in: groupID) == 2)
        #expect(store.mergeRemote([added, edit], in: groupID) == 0)
        #expect(store.groups[groupID]?.activeExpenses.first?.amountCents == 30_000)
    }

    @Test("Joining: claim a guest, or join by name; both are on Centre")
    func claimAndJoin() throws {
        let (store, folder) = tempStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let groupID = store.createGroup(name: "Hall", myName: "Host", guests: ["Bo"])
        let bo = try #require(store.groups[groupID]?.members.values.first { $0.displayName == "Bo" })
        store.claim(bo.id, participantID: "_bo", in: groupID)
        let claimed = try #require(store.groups[groupID]?.members[bo.id])
        #expect(claimed.isOnCentre)
        #expect(claimed.participantID == "_bo")
        #expect(store.me(in: groupID) == bo.id)

        store.join(as: "Cat", participantID: "_cat", in: groupID)
        #expect(store.groups[groupID]?.members.count == 3)
    }

    @Test("Sharing info and leaving are kept per phone, and old files still load")
    func persistence() throws {
        let (store, folder) = tempStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let groupID = store.createGroup(name: "Hall", myName: "Me", guests: ["Bo"])
        store.setCloud(SplitStore.CloudInfo(scope: .hosted, shareURL: URL(string: "https://www.icloud.com/share/x"),
                                            joinCode: "K7Q2MX"), for: groupID)
        store.leave(groupID)

        let reloaded = SplitStore(folder: folder)
        #expect(reloaded.cloud[groupID]?.joinCode == "K7Q2MX")
        #expect(reloaded.sortedGroups.isEmpty)
        // Leaving a shared group doesn't archive it for everyone else.
        #expect(reloaded.groups[groupID]?.group?.archived == false)

        // A file from before sharing: me and changes only.
        let oldID = UUID()
        let me = SplitMember(displayName: "Me", isGuest: false)
        let changes = [
            SplitChange(groupID: oldID, kind: .groupCreated, author: me.id, group: SplitGroup(id: oldID, name: "Old")),
            SplitChange(groupID: oldID, kind: .memberAdded, author: me.id, member: me)
        ]
        struct OldFile: Encodable { let me: UUID; let changes: [SplitChange] }
        try JSONEncoder().encode(OldFile(me: me.id, changes: changes))
            .write(to: folder.appending(path: "\(oldID.uuidString).json"))
        let withOld = SplitStore(folder: folder)
        #expect(withOld.me(in: oldID) == me.id)
        #expect(withOld.cloud[oldID] == nil)
    }
}
