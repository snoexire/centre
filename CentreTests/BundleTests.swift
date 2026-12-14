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

@Suite("Bundle cards")
struct BundleCardTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Hong_Kong")!
        return calendar
    }()

    private func day(_ d: Int, _ m: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: m, day: d, hour: 12))!
    }

    @Test("Cost you, your share and to get back count only split payments as shared")
    func splitFigures() {
        let figures = BundleFigures(payments: [
            .init(cents: 128_000, category: "Food", date: day(4), myShareCents: 32_000, owedBackCents: 96_000),
            .init(cents: 10_000, category: "Transport", date: day(5))
        ])
        #expect(figures.hasSplit)
        #expect(figures.costCents == 138_000)
        #expect(figures.myShareCents == 42_000)
        #expect(figures.owedBackCents == 96_000)
    }

    @Test("Dates: one day, one month, or across months")
    func subtitle() {
        let one = BundleFigures(payments: [.init(cents: 100, category: "Food", date: day(30, 11))])
        #expect(one.subtitle(calendar: calendar).hasSuffix("· 1 payment"))
        #expect(!one.hasSplit)
        let empty = BundleFigures(payments: [])
        #expect(empty.subtitle(calendar: calendar) == "No payments yet")
        let span = BundleFigures(payments: [.init(cents: 100, category: "Food", date: day(3)),
                                            .init(cents: 100, category: "Food", date: day(9))])
        #expect(span.subtitle(calendar: calendar).contains("–"))
        #expect(span.subtitle(calendar: calendar).hasSuffix("· 2 payments"))
    }

    @Test("A bundle linked to a Split group sends new payments there to wait")
    func linkedBundleAdd() throws {
        let container = try ModelContainer(
            for: CentreBundle.self, CentreExpense.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        let trip = CentreBundle(name: "Japan trip", symbol: "airplane", colorName: "red")
        let group = UUID()
        let other = UUID().uuidString
        trip.splitGroupID = group.uuidString
        let fresh = CentreExpense(amountInCents: 5_000, merchant: "Ichiran", category: "Food",
                                  paymentMethod: "Credit card", date: Date())
        let elsewhere = CentreExpense(amountInCents: 2_000, merchant: "Lawson", category: "Food",
                                      paymentMethod: "Cash", date: Date())
        elsewhere.splitGroupID = other
        context.insert(trip)
        context.insert(fresh)
        context.insert(elsewhere)

        trip.add([fresh, elsewhere])

        #expect(trip.linkedGroupID == group)
        #expect(fresh.bundleID == trip.id)
        #expect(fresh.splitGroupID == group.uuidString)
        #expect(fresh.isWaitingForSplit)
        #expect(fresh.splitSource == "Japan trip")
        // Already in another split: left there.
        #expect(elsewhere.bundleID == trip.id)
        #expect(elsewhere.splitGroupID == other)
    }

    @Test("An unlinked bundle only collects payments")
    func unlinkedBundleAdd() throws {
        let container = try ModelContainer(
            for: CentreBundle.self, CentreExpense.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        let trip = CentreBundle(name: "Day out", symbol: "bag.fill", colorName: "orange")
        let payment = CentreExpense(amountInCents: 1_000, merchant: "Cafe", category: "Food",
                                    paymentMethod: "Cash", date: Date())
        context.insert(trip)
        context.insert(payment)
        trip.add([payment])
        #expect(payment.bundleID == trip.id)
        #expect(payment.splitGroupID == nil)
    }
}
