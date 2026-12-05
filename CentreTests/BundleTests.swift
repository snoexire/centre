import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import Centre

@Suite("Bundles")
@MainActor
struct BundleTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong")!
        return calendar
    }()

    @Test("Totals, categories largest first, and days newest first")
    func summary() {
        let day1 = Date(timeIntervalSince1970: 1_800_000_000)
        let day2 = day1.addingTimeInterval(24 * 3600)
        let summary = BundleSummary(payments: [
            (12_000, "Food", day1),
            (4_000, "Transport", day1.addingTimeInterval(600)),
            (30_000, "Shopping", day2),
            (8_000, "Food", day2)
        ], calendar: calendar)

        #expect(summary.totalCents == 54_000)
        #expect(summary.count == 4)
        #expect(summary.byCategory.map(\.label) == ["Shopping", "Food", "Transport"])
        #expect(summary.byCategory.map(\.cents) == [30_000, 20_000, 4_000])
        #expect(summary.byDay.map(\.cents) == [38_000, 16_000])
        #expect(summary.firstDate == day1)
        #expect(summary.lastDate == day2)
    }

    @Test("An empty bundle adds up to nothing")
    func empty() {
        let summary = BundleSummary(payments: [])
        #expect(summary.totalCents == 0)
        #expect(summary.byCategory.isEmpty)
        #expect(summary.firstDate == nil)
    }

    @Test("Bundles are saved, and a payment is in one bundle at a time")
    func oneBundlePerPayment() throws {
        let container = try ModelContainer(
            for: CentreExpense.self, CentreBundle.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        let japan = CentreBundle(name: "Japan trip", symbol: "airplane", colorName: "red")
        let mongKok = CentreBundle(name: "Saturday in Mong Kok", symbol: "bag.fill", colorName: "orange")
        let payment = CentreExpense(amountInCents: 5_000, merchant: "Ichiran", category: "Food",
                                    paymentMethod: "Credit card", date: Date())
        context.insert(japan)
        context.insert(mongKok)
        context.insert(payment)

        payment.bundleID = japan.id
        payment.bundleID = mongKok.id
        try context.save()

        let japanID = japan.id
        let inJapan = try context.fetch(FetchDescriptor<CentreExpense>(
            predicate: #Predicate { $0.bundleID == japanID }
        ))
        #expect(inJapan.isEmpty)
        #expect(try context.fetch(FetchDescriptor<CentreBundle>()).count == 2)
        #expect(BundleStyle.color(named: "unknown") == .indigo)
    }
}

@Suite("Sample transactions")
@MainActor
struct SampleTransactionTests {
    @Test("50 samples, none in the future, and removing them keeps real payments")
    func addAndRemove() throws {
        let container = try ModelContainer(
            for: CentreExpense.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        let now = Date()
        let samples = SampleTransactions.make(now: now)
        #expect(samples.count == 50)
        #expect(samples.allSatisfy { $0.date <= now && $0.amountInCents > 0 })
        #expect(samples.contains { $0.amountInCents >= 30_000 })

        context.insert(CentreExpense(amountInCents: 100, merchant: "Real", category: "Food",
                                     paymentMethod: "Octopus", date: now))
        try SampleTransactions.add(to: context)
        #expect(try context.fetchCount(FetchDescriptor<CentreExpense>()) == 51)
        #expect(try SampleTransactions.removeAll(from: context) == 50)
        #expect(try context.fetch(FetchDescriptor<CentreExpense>()).map(\.merchant) == ["Real"])
    }
}
