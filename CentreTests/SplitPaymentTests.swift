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
        let pair = store.createGroup(name: "Ann", myName: "Me", guests: ["Ann"])
        let me = try #require(store.me(in: old))
        let members = try #require(store.groups[old]?.members.keys)
        store.save(SplitExpense(title: "Lunch", amountCents: 9_000, paidBy: me, splitType: .equal,
                                shares: members.map { SplitShare(memberID: $0, value: 1) },
                                date: Date().addingTimeInterval(3600)), in: old)

        #expect(SplitPaymentSheet.recentGroups(in: store).compactMap(\.group?.id) == [old, pair])
        #expect(SplitPaymentSheet.pairGroup(with: " ann ", in: store) == pair)
        #expect(SplitPaymentSheet.pairGroup(with: "Ben", in: store) == nil)
    }

}
