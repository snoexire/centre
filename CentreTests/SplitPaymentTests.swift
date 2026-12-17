import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("Splitting a payment")
@MainActor
struct SplitPaymentTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func expense(_ cents: Int, hoursAgo: Double, merchant: String = "Hotpot King") -> CentreExpense {
        CentreExpense(
            amountInCents: cents, merchant: merchant, category: "Food",
            paymentMethod: "Credit card", date: now.addingTimeInterval(-hoursAgo * 3600)
        )
    }

    @Test("The group expense is filled in with the short place name, amount and date")
    func prefill() {
        let payment = expense(128_000, hoursAgo: 1,
                              merchant: ExpensePlaceAnnotation.applying(group: .mc, service: "Café", preserving: "Social Corner"))
        let prefill = SplitPrefill(expense: payment)
        #expect(prefill.title == "Social Corner · Morningside Café")
        #expect(prefill.amountCents == 128_000)
        #expect(prefill.date == payment.date)
    }

    @Test("Google shop names stay out of Split even when a branch mentions a brand")
    func privatePlace() {
        let payment = expense(800, hoursAgo: 1, merchant: "Octopus purchase")
        PlaceFill.apply(NearbyShop(name: "洪記", distance: 6, googlePlaceID: "id", source: .google), to: payment)
        #expect(SplitPrefill(expense: payment).title == "Food")
        payment.merchant = ExpensePlaceAnnotation.applying(place: "Starbucks Sha Tin", preserving: "Bank text")
        #expect(SplitPrefill(expense: payment).title == "Bank text")
        payment.merchant = ExpensePlaceAnnotation.applying(place: "Starbucks", preserving: "Octopus purchase")
        #expect(SplitPrefill(expense: payment).title == "Starbucks")
    }

    @Test("Your share and what's owed back come from the linked group expense")
    func summary() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SplitStore(folder: folder)
        let groupID = store.createGroup(name: "Hotpot", myName: "Me", guests: ["Ann", "Ben", "Cat"])
        let me = try #require(store.me(in: groupID))
        let members = try #require(store.groups[groupID]?.members.keys)
        let shared = SplitExpense(
            title: "Hotpot King", amountCents: 128_000, paidBy: me, splitType: .equal,
            shares: members.map { SplitShare(memberID: $0, value: 1) }
        )
        store.save(shared, in: groupID)

        let payment = expense(128_000, hoursAgo: 1)
        #expect(SplitSummary(expense: payment, store: store) == nil)
        payment.splitGroupID = groupID.uuidString
        payment.splitExpenseID = shared.id.uuidString
        let summary = try #require(SplitSummary(expense: payment, store: store))
        #expect(summary.groupName == "Hotpot")
        #expect(summary.myShareCents == 32_000)
        #expect(summary.owedBackCents == 96_000)

        store.delete(shared, in: groupID)
        #expect(SplitSummary(expense: payment, store: store) == nil)
    }
}

@Suite("Split chooser")
@MainActor
struct SplitChooserTests {
    @Test("The payment line says Today, Yesterday or the date")
    func whenText() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong")!
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let today = SplitPaymentSheet.whenText(place: "Hotpot King", date: now.addingTimeInterval(-600), now: now, calendar: calendar)
        #expect(today.hasPrefix("Hotpot King · Today "))
        let yesterday = SplitPaymentSheet.whenText(place: "Muji", date: now.addingTimeInterval(-86_400), now: now, calendar: calendar)
        #expect(yesterday.hasPrefix("Muji · Yesterday "))
    }

    @Test("Groups are listed by when they were last used, and one person reuses your pair group")
    func groupsAndPairs() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SplitStore(folder: folder)
        let old = store.createGroup(name: "Old", myName: "Me", guests: ["Ann", "Ben"])
        let pair = store.createGroup(name: "Ann", myName: "Me", guests: ["Ann"], pair: true)
        let me = try #require(store.me(in: old))
        let members = try #require(store.groups[old]?.members.keys)
        store.save(SplitExpense(title: "Lunch", amountCents: 9_000, paidBy: me, splitType: .equal,
                                shares: members.map { SplitShare(memberID: $0, value: 1) },
                                date: Date().addingTimeInterval(3600)), in: old)

        #expect(SplitPaymentSheet.recentGroups(in: store).compactMap(\.group?.id) == [old])
        #expect(store.sortedPairs.compactMap(\.group?.id) == [pair])
        let ann = try #require(store.friends().first { $0.nameKey == "ann" })
        #expect(store.pairGroup(with: ann) == pair)
        // Someone typed as new never reuses another person's split.
        #expect(store.pairGroup(with: .guest(named: "Ann")) == nil)
    }

    @Test("One person is a pair until a third joins; old pairs are recognised by name")
    func pairs() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SplitStore(folder: folder)
        let pair = store.createGroup(name: "Bo", myName: "Me", guests: ["Bo"], pair: true)
        let twoPersonGroup = store.createGroup(name: "Gym", myName: "Me", guests: ["Bo"])
        #expect(store.isPair(try #require(store.groups[pair])))
        #expect(!store.isPair(try #require(store.groups[twoPersonGroup])))

        store.addGuest(named: "Cat", to: pair)
        #expect(!store.isPair(try #require(store.groups[pair])))

        // Saved before isPair existed: two people, named after the other one.
        let samGroup = SplitGroup(name: "Sam")
        let old = SplitLedger(changes: [
            SplitChange(groupID: samGroup.id, kind: .groupCreated, group: samGroup),
            SplitChange(groupID: samGroup.id, kind: .memberAdded, member: SplitMember(displayName: "Me", isGuest: false)),
            SplitChange(groupID: samGroup.id, kind: .memberAdded, member: SplitMember(displayName: "sam", isGuest: true))
        ])
        let me = try #require(old.members.values.first { $0.displayName == "Me" }?.id)
        #expect(old.isPair(me: me))
    }

    @Test("A group saved without isPair still loads")
    func oldGroupDecodes() throws {
        let json = #"{"id":"\#(UUID().uuidString)","name":"Hall","currency":"HKD","createdAt":0,"archived":false}"#
        let group = try JSONDecoder().decode(SplitGroup.self, from: Data(json.utf8))
        #expect(group.isPair == nil)
    }

    @Test("Guests aren't on Centre; invite and reminder texts")
    func notOnCentre() {
        #expect(!SplitMember(displayName: "Bo", isGuest: true).isOnCentre)
        #expect(SplitMember(displayName: "Bo", isGuest: true, participantID: "_abc").isOnCentre)
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        #expect(SplitStore.reminder(to: "Bo", amountCents: 4_000, group: nil, defaults: defaults)
                == "Hi Bo, you owe me HK$40.00. Thanks!")
        #expect(SplitStore.reminder(to: "Bo", amountCents: 4_000, group: "Hotpot", defaults: defaults)
                == "Hi Bo, for Hotpot you owe me HK$40.00. Thanks!")
        #expect(SplitStore.invite(to: "Bo", link: URL(string: "https://example.com/c")).hasSuffix("https://example.com/c"))
        #expect(SplitStore.invite(to: "Bo", link: nil).hasPrefix("Hi Bo, I'm using Centre"))
    }
}

@Suite("Budget counts your share")
struct BudgetShareTests {
    @Test("A split payment counts only your part")
    func yourPart() {
        #expect(BudgetShare.counted(amountCents: 12000, myShareCents: 3000, totalCents: 12000) == 3000)
    }

    @Test("Paying for yourself alone counts everything")
    func whole() {
        #expect(BudgetShare.counted(amountCents: 5000, myShareCents: 5000, totalCents: 5000) == 5000)
    }

    @Test("A group in another currency scales the share")
    func otherCurrency() {
        // HK$100 payment, your share is a quarter of the group's total.
        #expect(BudgetShare.counted(amountCents: 10000, myShareCents: 250, totalCents: 1000) == 2500)
    }

    @Test("Odd numbers fall back to the whole payment", arguments: [(-1, 100), (200, 100), (50, 0)])
    func fallback(_ share: Int, _ total: Int) {
        #expect(BudgetShare.counted(amountCents: 7000, myShareCents: share, totalCents: total) == 7000)
    }

    @Test("Zero share counts nothing")
    func zero() {
        #expect(BudgetShare.counted(amountCents: 7000, myShareCents: 0, totalCents: 7000) == 0)
    }
}
