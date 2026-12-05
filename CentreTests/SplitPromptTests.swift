import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("Split this?")
@MainActor
struct SplitPromptTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func expense(_ cents: Int, hoursAgo: Double, merchant: String = "Hotpot King") -> CentreExpense {
        CentreExpense(
            amountInCents: cents, merchant: merchant, category: "Food",
            paymentMethod: "Credit card", date: now.addingTimeInterval(-hoursAgo * 3600)
        )
    }

    @Test("Asks about the newest recent payment over the amount")
    func newestBigPayment() {
        let small = expense(12_000, hoursAgo: 1)
        let older = expense(50_000, hoursAgo: 30)
        let newer = expense(128_000, hoursAgo: 2)
        let picked = SplitPrompt.candidate(in: [small, older, newer], thresholdCents: 30_000, now: now)
        #expect(picked === newer)
    }

    @Test("Never asks twice, for split payments, old payments, or when off")
    func skips() {
        let handled = expense(50_000, hoursAgo: 1)
        handled.splitPromptHandled = true
        let split = expense(50_000, hoursAgo: 1)
        split.splitExpenseID = UUID().uuidString
        let old = expense(50_000, hoursAgo: 24 * 8)
        #expect(SplitPrompt.candidate(in: [handled, split, old], thresholdCents: 30_000, now: now) == nil)
        #expect(SplitPrompt.candidate(in: [expense(50_000, hoursAgo: 1)], thresholdCents: 0, now: now) == nil)
    }

    @Test("Exactly the amount counts")
    func boundary() {
        let exact = expense(30_000, hoursAgo: 1)
        #expect(SplitPrompt.candidate(in: [exact], thresholdCents: 30_000, now: now) === exact)
    }

    @Test("The group expense is filled in with the short place name, amount and date")
    func prefill() {
        let payment = expense(128_000, hoursAgo: 1,
                              merchant: ExpensePlaceAnnotation.applying(group: .mc, service: "Café", preserving: "Social Corner"))
        let prefill = SplitPrompt.prefill(for: payment)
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
