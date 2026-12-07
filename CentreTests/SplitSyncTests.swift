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

    @Test("A friend on Centre is one friend everywhere, and replaces a guest with their name")
    func friendsByID() throws {
        let (store, folder) = tempStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let pair = store.createGroup(name: "Leo", myName: "Me", guests: ["Leo"], pair: true)
        let hall = store.createGroup(name: "Hall", myName: "Me", guests: ["Leo", "Bo"])
        let leo = try #require(store.groups[hall]?.members.values.first { $0.displayName == "Leo" })
        store.link(leo.id, to: "_leo", in: hall)

        let friends = store.friends()
        #expect(friends.filter { $0.nameKey == "leo" }.map(\.participantID) == ["_leo"])
        #expect(friends.contains { $0.nameKey == "bo" && !$0.isOnCentre })
        #expect(store.friendIDs == ["_leo"])

        // Splitting with Leo on Centre finds the old split with guest Leo,
        // which can then be shared with him.
        let onCentre = try #require(friends.first { $0.isOnCentre })
        #expect(store.pairGroup(with: onCentre) == pair)
        let guest = try #require(store.groups[pair]?.other(than: store.me(in: pair)))
        store.link(guest.id, to: "_leo", in: pair)
        #expect(store.groups[pair]?.members[guest.id]?.participantID == "_leo")
        #expect(store.pairGroup(with: onCentre) == pair)
    }

    @Test("The host of a group you joined is known by the group's iCloud owner")
    func hostIsFriend() throws {
        let (store, folder) = tempStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let groupID = store.createGroup(name: "Hall", myName: "Anvay", guests: ["Leo"])
        let leo = try #require(store.groups[groupID]?.members.values.first { $0.displayName == "Leo" })
        // As Leo's phone sees it after joining: the member with his ID is him.
        store.link(leo.id, to: "_leo", in: groupID)
        store.setMe(leo.id, in: groupID)
        store.setCloud(SplitStore.CloudInfo(scope: .joined, ownerName: "_anvay"), for: groupID)
        #expect(store.friendIDs == ["_anvay"])
        // Anyone in a group can add a friend on Centre, who keeps their ID.
        let friend = SplitFriend(name: "Cat", memberID: UUID(), fromGroup: "", isPair: false, participantID: "_cat")
        #expect(store.member(for: friend).participantID == "_cat")
        #expect(store.member(for: .guest(named: "Dan")).isGuest)
    }

    @Test("An invite is only read by the friend it's for, and only as an https link")
    func inviteRecords() throws {
        let zone = CKRecordZone.ID(zoneName: SplitCloud.zoneName(UUID()), ownerName: CKCurrentUserDefaultName)
        let url = try #require(URL(string: "https://www.icloud.com/share/abc"))
        let record = SplitCloud.inviteRecord(url: url, groupID: UUID(), to: "_leo", zoneID: zone)
        #expect(SplitCloud.inviteURL(from: record, to: "_leo") == url)
        #expect(SplitCloud.inviteURL(from: record, to: "_bo") == nil)
        record["url"] = "http://example.com" as NSString
        #expect(SplitCloud.inviteURL(from: record, to: "_leo") == nil)
        // Not a change, so the change log never takes it.
        #expect(SplitCloud.change(from: record) == nil)
    }

    @Test("Invites go in the smallest shared group with that friend")
    func carrierGroup() throws {
        let (store, folder) = tempStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let big = store.createGroup(name: "Hall", myName: "Me", guests: ["Leo", "Bo", "Cat"])
        let pair = store.createGroup(name: "Leo", myName: "Me", guests: ["Leo"], pair: true)
        let local = store.createGroup(name: "Gym", myName: "Me", guests: ["Leo"])
        for groupID in [big, pair, local] {
            let leo = try #require(store.groups[groupID]?.members.values.first { $0.displayName == "Leo" })
            store.link(leo.id, to: "_leo", in: groupID)
        }
        for groupID in [big, pair] {
            store.setCloud(SplitStore.CloudInfo(scope: .hosted), for: groupID)
        }
        // The local group isn't in iCloud, so Leo can't read anything there.
        #expect(store.sharedGroups(with: "_leo") == [pair, big])
        #expect(store.sharedGroups(with: "_bo").isEmpty)
    }

    @Test("Searching people finds names starting with what's typed first; a taken name is a different person")
    func peopleSearch() {
        let friends = ["Leonard", "Ann Leo", "Leo", "Bo"].map {
            SplitFriend(name: $0, memberID: UUID(), fromGroup: "Hall", isPair: false, participantID: nil)
        }
        #expect(PeopleSearch.matches(for: "leo", in: friends).map(\.name) == ["Leonard", "Leo", "Ann Leo"])
        #expect(PeopleSearch.matches(for: "", in: friends).count == 4)
        #expect(PeopleSearch.newPersonTitle(for: "Leo", friends: friends, takenNames: []) == "Add a different “Leo”")
        #expect(PeopleSearch.newPersonTitle(for: "Cat", friends: friends, takenNames: []) == "Add “Cat”")
        #expect(PeopleSearch.newPersonTitle(for: "Cat", friends: friends, takenNames: ["cat"]) == "Add a different “Cat”")
        #expect(PeopleSearch.newPersonTitle(for: "", friends: friends, takenNames: []) == nil)
    }

    @Test("Re-hosting: members on Centre in join order, the old host left out, the next one each day")
    func rehostOrder() throws {
        let (store, folder) = tempStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let groupID = store.createGroup(name: "Hall", myName: "Me", guests: ["Guest"])
        store.join(as: "Bo", participantID: "_bo", in: groupID)
        store.join(as: "Cat", participantID: "_cat", in: groupID)
        store.join(as: "Host", participantID: "_host", in: groupID)
        let order = store.rehostOrder(for: groupID, oldHost: "_host")
        #expect(order == ["_bo", "_cat"])
        let lost = Date()
        #expect(SplitStore.rehostCandidate(order: order, lostAt: lost, now: lost) == "_bo")
        #expect(SplitStore.rehostCandidate(order: order, lostAt: lost, now: lost.addingTimeInterval(86_400 * 1.5)) == "_cat")
        #expect(SplitStore.rehostCandidate(order: [], lostAt: lost) == nil)
    }

    @Test("Renaming changes only the name")
    func renameMember() throws {
        let (store, folder) = tempStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let groupID = store.createGroup(name: "Hall", myName: "Me", guests: ["Leo"])
        let leo = try #require(store.groups[groupID]?.members.values.first { $0.displayName == "Leo" })
        store.rename(member: leo.id, to: "  Leo Chan ", in: groupID)
        let renamed = try #require(store.groups[groupID]?.members[leo.id])
        #expect(renamed.displayName == "Leo Chan")
        #expect(renamed.isGuest == leo.isGuest)
        store.rename(member: leo.id, to: "   ", in: groupID)
        #expect(store.groups[groupID]?.members[leo.id]?.displayName == "Leo Chan")
    }

    @Test("Mark paid takes part of the amount, never more than owed")
    func partialPayment() {
        #expect(GroupDetailView.paidCents("50", owed: 12_000) == 5_000)
        #expect(GroupDetailView.paidCents("120.00", owed: 12_000) == 12_000)
        #expect(GroupDetailView.paidCents("121", owed: 12_000) == nil)
        #expect(GroupDetailView.paidCents("abc", owed: 12_000) == nil)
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

    @Test("Joining adds you as yourself; a guest who was you is merged, keeping what they paid and owe")
    func joinAndMerge() throws {
        let (store, folder) = tempStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let groupID = store.createGroup(name: "Hall", myName: "Host", guests: ["Leo"])
        let host = try #require(store.me(in: groupID))
        let leo = try #require(store.groups[groupID]?.members.values.first { $0.displayName == "Leo" })
        // Leo paid HK$100 for both; the host paid Leo back HK$20.
        store.save(SplitExpense(title: "Pizza", amountCents: 10_000, paidBy: leo.id, splitType: .equal,
                                shares: [SplitShare(memberID: host, value: 1), SplitShare(memberID: leo.id, value: 1)]),
                   in: groupID)
        store.recordPayment(from: host, to: leo.id, amountCents: 2_000, in: groupID)

        // Leo joins with his Chinese name.
        store.join(as: "Yi Guo Zhao", participantID: "_leo", in: groupID)
        let yi = try #require(store.groups[groupID]?.members.values.first { $0.displayName == "Yi Guo Zhao" })
        #expect(yi.isOnCentre)
        #expect(store.groups[groupID]?.members.count == 3)

        store.merge(leo.id, into: yi.id, in: groupID)
        let ledger = try #require(store.groups[groupID])
        #expect(ledger.members.count == 2)
        #expect(ledger.members[leo.id] == nil)
        #expect(ledger.activeExpenses.first?.paidBy == yi.id)
        #expect(ledger.balances[yi.id] == 3_000)
        #expect(ledger.balances[host] == -3_000)

        // Only guests can be merged, and only into someone in the group.
        store.merge(yi.id, into: host, in: groupID)
        store.merge(UUID(), into: host, in: groupID)
        #expect(store.groups[groupID]?.members.count == 2)
    }

    @Test("A guest merged into someone who shared the same expense keeps one share")
    func mergeSharedExpense() throws {
        let (store, folder) = tempStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let groupID = store.createGroup(name: "Hall", myName: "Host", guests: ["Leo", "Yi"])
        let host = try #require(store.me(in: groupID))
        let members = try #require(store.groups[groupID]?.members)
        let leo = try #require(members.values.first { $0.displayName == "Leo" })
        let yi = try #require(members.values.first { $0.displayName == "Yi" })
        store.link(yi.id, to: "_yi", in: groupID)
        store.save(SplitExpense(title: "Taxi", amountCents: 9_000, paidBy: host, splitType: .exact,
                                shares: [SplitShare(memberID: host, value: 3_000),
                                         SplitShare(memberID: leo.id, value: 3_000),
                                         SplitShare(memberID: yi.id, value: 3_000)]), in: groupID)
        store.merge(leo.id, into: yi.id, in: groupID)
        let shares = try #require(store.groups[groupID]?.activeExpenses.first?.shares)
        #expect(shares.count == 2)
        #expect(shares.first { $0.memberID == yi.id }?.value == 6_000)
        #expect(store.groups[groupID]?.balances[yi.id] == -6_000)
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
