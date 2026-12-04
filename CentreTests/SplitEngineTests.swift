import Foundation
import Testing
@testable import Centre

@Suite("Split engine")
struct SplitEngineTests {
    // Fixed IDs so "sorted by member ID" is predictable: a < b < c.
    let a = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    let b = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!
    let c = UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!

    private func expense(
        _ amount: Int, paidBy: UUID, _ type: SplitType, _ shares: [(UUID, Int)]
    ) -> SplitExpense {
        SplitExpense(
            title: "Dinner",
            amountCents: amount,
            paidBy: paidBy,
            splitType: type,
            shares: shares.map { SplitShare(memberID: $0.0, value: $0.1) }
        )
    }

    @Test("Equal split rounds to the cent, extra cent to the first member by ID")
    func equal() throws {
        let owed = try SplitEngine.owed(by: expense(10_000, paidBy: a, .equal, [(c, 0), (a, 0), (b, 0)]))
        #expect(owed == [a: 3334, b: 3333, c: 3333])
    }

    @Test("Exact amounts must add up to the total")
    func exact() throws {
        let owed = try SplitEngine.owed(by: expense(10_000, paidBy: a, .exact, [(a, 5000), (b, 3000), (c, 2000)]))
        #expect(owed == [a: 5000, b: 3000, c: 2000])
        #expect(throws: SplitEngine.SplitError.exactDoesNotAddUp(expected: 10_000, actual: 9_000)) {
            try SplitEngine.owed(by: expense(10_000, paidBy: a, .exact, [(a, 5000), (b, 4000)]))
        }
    }

    @Test("Percentages must total 100")
    func percentage() throws {
        let owed = try SplitEngine.owed(by: expense(10_000, paidBy: a, .percentage, [(a, 5000), (b, 2500), (c, 2500)]))
        #expect(owed == [a: 5000, b: 2500, c: 2500])
        #expect(throws: SplitEngine.SplitError.percentagesDoNotAddUp(actualBasisPoints: 9000)) {
            try SplitEngine.owed(by: expense(10_000, paidBy: a, .percentage, [(a, 5000), (b, 4000)]))
        }
    }

    @Test("Shares 2 : 1 : 1")
    func shares() throws {
        let owed = try SplitEngine.owed(by: expense(10_000, paidBy: a, .shares, [(a, 2), (b, 1), (c, 1)]))
        #expect(owed == [a: 5000, b: 2500, c: 2500])
    }

    @Test("Every split adds up to exactly the amount", arguments: [1, 2, 7, 99, 100, 1001, 12_345, 99_999])
    func neverLosesACent(amount: Int) throws {
        for type in [SplitType.equal, .percentage, .shares] {
            let shares: [(UUID, Int)] = type == .percentage ? [(a, 3333), (b, 3333), (c, 3334)] : [(a, 1), (b, 2), (c, 4)]
            let owed = try SplitEngine.owed(by: expense(amount, paidBy: a, type, shares))
            #expect(owed.values.reduce(0, +) == amount)
        }
    }

    @Test("Nobody included or a zero amount is rejected")
    func invalid() {
        #expect(throws: SplitEngine.SplitError.nobodyIncluded) {
            try SplitEngine.owed(by: expense(1000, paidBy: a, .equal, []))
        }
        #expect(throws: SplitEngine.SplitError.amountNotPositive) {
            try SplitEngine.owed(by: expense(0, paidBy: a, .equal, [(a, 0)]))
        }
    }

    @Test("Balances add up to zero, and paying back moves the payer toward zero")
    func balances() {
        let dinner = expense(30_000, paidBy: a, .equal, [(a, 0), (b, 0), (c, 0)])
        var balances = SplitEngine.balances(members: [a, b, c], expenses: [dinner], payments: [])
        #expect(balances == [a: 20_000, b: -10_000, c: -10_000])
        #expect(balances.values.reduce(0, +) == 0)

        let payBack = SplitPayment(from: b, to: a, amountCents: 10_000)
        balances = SplitEngine.balances(members: [a, b, c], expenses: [dinner], payments: [payBack])
        #expect(balances == [a: 10_000, b: 0, c: -10_000])
        #expect(balances.values.reduce(0, +) == 0)
    }

    @Test("Deleted expenses and payments don't count")
    func deletedIgnored() {
        var dinner = expense(30_000, paidBy: a, .equal, [(a, 0), (b, 0), (c, 0)])
        dinner.deleted = true
        #expect(SplitEngine.balances(members: [a, b, c], expenses: [dinner], payments: []) == [a: 0, b: 0, c: 0])
    }

    @Test("Simplify debts settles everyone in at most n − 1 payments")
    func simplify() {
        let transfers = SplitEngine.simplify([a: 5000, b: -2000, c: -3000])
        #expect(transfers.count <= 2)
        #expect(transfers.contains(.init(from: c, to: a, amountCents: 3000)))
        #expect(transfers.contains(.init(from: b, to: a, amountCents: 2000)))

        var settled = [a: 5000, b: -2000, c: -3000]
        for transfer in transfers {
            settled[transfer.from, default: 0] += transfer.amountCents
            settled[transfer.to, default: 0] -= transfer.amountCents
        }
        #expect(settled.values.allSatisfy { $0 == 0 })
    }

    @Test("Replaying the change log: later edit wins, delete beats an earlier edit, unknown kinds skipped")
    func ledger() {
        let group = UUID()
        let t0 = Date(timeIntervalSince1970: 1_000)
        var dinner = expense(30_000, paidBy: a, .equal, [(a, 0), (b, 0)])
        dinner.editedAt = t0
        var edited = dinner
        edited.amountCents = 40_000
        edited.editedAt = t0.addingTimeInterval(60)
        var deleted = dinner
        deleted.deleted = true
        deleted.editedAt = t0.addingTimeInterval(120)
        var staleEdit = dinner
        staleEdit.amountCents = 1
        staleEdit.editedAt = t0.addingTimeInterval(30)

        var unknown = SplitChange(groupID: group, kind: .expenseAdded, at: t0)
        unknown.kind = "receiptAttached"

        let changes = [
            SplitChange(groupID: group, kind: .memberAdded, at: t0, member: SplitMember(id: a, displayName: "Alex", isGuest: false)),
            SplitChange(groupID: group, kind: .expenseAdded, at: t0, expense: dinner),
            SplitChange(groupID: group, kind: .expenseEdited, at: t0.addingTimeInterval(60), expense: edited),
            SplitChange(groupID: group, kind: .expenseEdited, at: t0.addingTimeInterval(90), expense: staleEdit),
            unknown
        ]
        #expect(SplitLedger(changes: changes).expenses[dinner.id]?.amountCents == 40_000)

        let withDelete = changes + [SplitChange(groupID: group, kind: .expenseDeleted, at: t0.addingTimeInterval(120), expense: deleted)]
        #expect(SplitLedger(changes: withDelete).activeExpenses.isEmpty)
    }
}
