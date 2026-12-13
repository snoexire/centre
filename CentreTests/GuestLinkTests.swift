import Foundation
import Testing
@testable import Centre

@Suite("Link a guest from another split")
@MainActor
struct GuestLinkTests {
    private func guest(_ name: String, pair: Bool = false, linkedTo id: String? = nil) -> GuestLinkCandidate {
        GuestLinkCandidate(member: SplitMember(displayName: name, isGuest: id == nil, participantID: id),
                           group: SplitGroup(name: pair ? name : "Hotpot"), isPair: pair, participantIDs: [])
    }

    private func match(_ guests: [GuestLinkCandidate], name: String = "Leo Chan",
                       dismissed: [UUID: Set<String>] = [:]) -> UUID? {
        GuestLinkCandidate.bestMatch(for: name, participantID: "_leo", in: guests, dismissed: dismissed)?.id
    }

    @Test("Full names ignore case and spacing")
    func exactMatch() {
        let leo = guest("  lEoCHAN ")
        #expect(match([leo], name: " Leo   Chan ") == leo.id)
    }

    @Test("A guest can match just the first name")
    func firstName() {
        let leo = guest("Leo")
        #expect(match([leo], name: "  LEO Chan") == leo.id)
    }

    @Test("No prefix, surname, shared first name with different surnames, or blank matches")
    func noMatch() {
        #expect(match([guest("Leo")], name: "Jack") == nil)
        #expect(match([guest("Le"), guest("Chan"), guest("Leo Wong")]) == nil)
        #expect(match([guest(" ")], name: "  ") == nil)
    }

    @Test("A claimed guest is never suggested, even for another account")
    func alreadyLinked() {
        #expect(match([guest("Leo", linkedTo: "_leo"), guest("Leo", linkedTo: "_other")]) == nil)
    }

    @Test("Personal splits take priority, then exact names, with one result")
    func severalMatches() {
        let group = guest("Leo Chan")
        let pair = guest("Leo", pair: true)
        let exact = guest("Leo Chan", pair: true)
        #expect(match([group, pair]) == pair.id)
        #expect(match([pair, group, exact]) == exact.id)
        #expect(match([pair, group], dismissed: [pair.id: ["_leo"]]) == group.id)
    }

    @Test("Not him stays local across reloads, only for this account and guest")
    func dismissed() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SplitStore(folder: folder)
        let pair = store.createGroup(name: "Leo", myName: "Me", guests: ["Leo"], pair: true)
        let hall = store.createGroup(name: "Hall", myName: "Me", guests: ["Jack"])
        let leo = try #require(store.linkCandidates(except: hall).first)
        let log = store.changes(in: pair)
        store.dismissLink(leo, to: "_leo")

        let reloaded = SplitStore(folder: folder)
        #expect(reloaded.changes(in: pair) == log)
        let guests = reloaded.linkCandidates(except: hall)
        #expect(match(guests, dismissed: reloaded.dismissedLinks) == nil)
        #expect(GuestLinkCandidate.bestMatch(for: "Leo", participantID: "_other", in: guests,
                                             dismissed: reloaded.dismissedLinks)?.id == leo.id)
        #expect(reloaded.manualLinkCandidates(except: hall, to: "_leo").map(\.id) == [leo.id])
    }

    @Test("The original personal split gets the account and keeps its balance")
    func linkPersonalSplit() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SplitStore(folder: folder)
        let pair = store.createGroup(name: "Leo", myName: "Me", guests: ["Leo"], pair: true)
        let me = try #require(store.me(in: pair))
        let leo = try #require(store.groups[pair]?.other(than: me))
        store.save(SplitExpense(title: "Dinner", amountCents: 16_000, paidBy: me, splitType: .equal,
                                shares: [SplitShare(memberID: me, value: 1),
                                         SplitShare(memberID: leo.id, value: 1)]), in: pair)
        let hotpot = store.createGroup(name: "Hotpot", myName: "Me", guests: ["Leo"])
        let hall = store.createGroup(name: "Hall", myName: "Me", guests: ["Leo Chan", "Bo"])
        let member = try #require(store.groups[hall]?.members.values.first { $0.displayName == "Leo Chan" })
        store.link(member.id, to: "_leo", in: hall)
        let target = try #require(store.linkTarget(member.id, in: hall))
        let before = store.groups[hall]
        let guests = store.linkCandidates(except: hall)
        #expect(Set(guests.map(\.group.id)) == [pair, hotpot])
        let pick = try #require(GuestLinkCandidate.bestMatch(for: target.member.displayName,
            participantID: target.participantID, in: guests, dismissed: store.dismissedLinks))
        #expect(pick.group.id == pair)
        #expect(store.manualLinkCandidates(except: hall, to: "_leo").map(\.id) == [leo.id])
        #expect(store.canLink(pick, to: target))

        store.link(pick.id, to: target.participantID, in: pick.group.id)
        #expect(!store.canLink(pick, to: target))
        #expect(store.groups[pair]?.members[leo.id]?.participantID == "_leo")
        #expect(store.groups[pair]?.members[leo.id]?.isGuest == false)
        #expect(store.groups[pair]?.balances[leo.id] == -8_000)
        #expect(store.groups[hall] == before)
        #expect(store.groups[hotpot]?.members.values.contains { $0.isGuest } == true)
        #expect(!store.linkCandidates(except: hall).contains { $0.id == leo.id })
    }

    @Test("A refresh changing the selected split requires a fresh confirmation")
    func staleSelection() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SplitStore(folder: folder)
        let pair = store.createGroup(name: "Leo", myName: "Me", guests: ["Leo"], pair: true)
        let hall = store.createGroup(name: "Hall", myName: "Me", guests: ["Leo Chan"])
        let member = try #require(store.groups[hall]?.other(than: store.me(in: hall)))
        store.link(member.id, to: "_leo", in: hall)
        let target = try #require(store.linkTarget(member.id, in: hall))
        let pick = try #require(store.linkCandidates(except: hall).first)
        #expect(store.canLink(pick, to: target))
        store.addGuest(named: "Bo", to: pair)
        #expect(!store.canLink(pick, to: target))
    }

    @Test("No self, unresolved host, or duplicate account in the guest's group")
    func membership() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SplitStore(folder: folder)
        let hall = store.createGroup(name: "Hall", myName: "Leo Chan", guests: ["Me"])
        let host = try #require(store.me(in: hall))
        let me = try #require(store.groups[hall]?.other(than: host))
        store.link(me.id, to: "_me", in: hall)
        store.setMe(me.id, in: hall)
        #expect(store.linkTarget(me.id, in: hall) == nil)
        #expect(store.linkTarget(host, in: hall) == nil)
        store.setCloud(SplitStore.CloudInfo(scope: .joined, ownerName: "_leo"), for: hall)
        #expect(store.linkTarget(host, in: hall)?.participantID == "_leo")

        let group = store.createGroup(name: "Taxi", myName: "Me", guests: ["Leo", "Leonard"])
        let friend = try #require(store.groups[group]?.members.values.first { $0.displayName == "Leonard" })
        store.link(friend.id, to: "_leo", in: group)
        #expect(match(store.linkCandidates(except: hall)) == nil)
        #expect(store.manualLinkCandidates(except: hall, to: "_leo").isEmpty)
        #expect(store.manualLinkCandidates(except: hall, to: "_jack").map(\.member.displayName) == ["Leo"])
    }
}

@Suite("One person is a personal split")
@MainActor
struct PersonalSplitTests {
    private func makeStore() -> SplitStore {
        SplitStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
    }

    @Test("Adding one new person makes a personal split named after them")
    func newPair() {
        let store = makeStore()
        let id = store.personalSplit(with: .guest(named: "Leo"), myName: "Me")
        #expect(store.groups[id]?.group?.isPair == true)
        #expect(store.groups[id]?.group?.name == "Leo")
        #expect(store.groups[id]?.members.count == 2)
    }

    @Test("Adding the same person again opens the split you already have")
    func reusesPair() {
        let store = makeStore()
        let first = store.personalSplit(with: .guest(named: "Leo"), myName: "Me")
        let friend = store.friends().first { $0.name == "Leo" } ?? .guest(named: "Leo")
        let second = store.personalSplit(with: friend, myName: "Me")
        #expect(second == first)
        #expect(store.sortedPairs.count == 1)
    }
}

@Suite("Leaving and deleting when settled")
@MainActor
struct LeaveTests {
    private func makeStore() -> SplitStore {
        SplitStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory))
    }

    @Test("A fresh personal split is settled and can be deleted")
    func deletePair() {
        let store = makeStore()
        let id = store.personalSplit(with: .guest(named: "Leo"), myName: "Me")
        #expect(store.isSettled(id))
        store.leave(id)
        #expect(!store.sortedPairs.contains { $0.group?.id == id })
    }

    @Test("Someone who is owed money can't leave until it's settled")
    func blockedWhileOwed() {
        let store = makeStore()
        let id = store.createGroup(name: "Hotpot", myName: "Me", guests: ["Leo", "Mei"])
        let ledger = store.groups[id]!
        let me = store.me(in: id)!
        let expense = SplitExpense(title: "Dinner", amountCents: 20_000, paidBy: me, splitType: .equal,
                                   shares: ledger.members.keys.map { SplitShare(memberID: $0, value: 1) })
        store.save(expense, in: id)
        #expect(!store.isSettled(id))
        store.leave(id)
        #expect(store.sortedRealGroups.contains { $0.group?.id == id })
    }
}

