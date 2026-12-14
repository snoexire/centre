import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import Centre

@Suite("Octopus top-ups")
@MainActor
struct TopUpTests {
    @Test("Card merchant names match in English and both Chinese scripts")
    func merchantNames() {
        for name in ["Octopus", "OCTOPUS CARDS LTD", "OCTOPUS CARDS LIMITED HK",
                     "Wallet Octopus Cards Ltd", "八達通", "香港八达通有限公司"] {
            #expect(TopUpMerchants.isTopUp(merchant: name))
        }
        for name in ["Tea House", "McDonald's", "Octopus Bar", "FOTD OCTOPUS", "The Octopus Restaurant"] {
            #expect(!TopUpMerchants.isTopUp(merchant: name))
        }
    }

    @Test("Top-up is under More and uses the cyan plus icon")
    func categoryAppearance() {
        #expect(CentreOptions.categories.contains("Top-up"))
        #expect(!ExpenseCategoryTiles.primaryCategories.contains("Top-up"))
        #expect(categorySymbol("Top-up") == "plus.circle.fill")
        #expect(categoryColor("Top-up") == .cyan)
    }

    private func withImports(_ test: (ModelContext) throws -> Void) throws {
        let container = try ModelContainer(
            for: CentreExpense.self, PaymentImportEvent.self, PaymentSourceSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let notifications = PaymentImportService.notifiesPayments
        PaymentImportService.notifiesPayments = false
        defer { PaymentImportService.notifiesPayments = notifications }
        try test(ModelContext(container))
    }

    @Test("Immediate and approved card top-ups keep the merchant and amount without a location",
          arguments: [("OCTOPUS CARDS LTD", true), ("Octopus", false),
                      ("Octopus Cards Limited", true), ("Octopus Cards Limited", false)])
    func cardImport(merchant: String, enabled: Bool) throws {
        try withImports { context in
            let source = PaymentSourceSettings(
                notificationLabel: "Test Bank", paymentType: "Credit card", recordingEnabled: enabled
            )
            source.discoveryNotificationAttempted = true
            context.insert(source)
            try context.save()

            let date = Date()
            _ = try PaymentImportService.record(
                title: source.notificationLabel, subtitle: merchant, body: "HK$200.00", date: date,
                latitude: 22.3193, longitude: 114.1694, accuracy: 10, context: context
            )
            if !enabled {
                #expect(try context.fetch(FetchDescriptor<CentreExpense>()).isEmpty)
                let events = try context.fetch(FetchDescriptor<PaymentImportEvent>())
                let waiting = try #require(events.first)
                #expect(waiting.parsedLatitude == nil)
                // Simulate a payment that was already waiting before the update.
                waiting.parsedLatitude = 22.3193
                waiting.parsedLongitude = 114.1694
                waiting.parsedLocationAccuracy = 10
                waiting.parsedLocationCapturedAt = date
                try context.save()
                let candidate = PaymentImportService.approvalCandidate(for: source, waitingEvents: events)
                #expect(try PaymentImportService.approve(candidate, context: context) == .recorded)
            }
            let expenses = try context.fetch(FetchDescriptor<CentreExpense>())
            #expect(expenses.count == 1)
            let expense = try #require(expenses.first)
            #expect(expense.merchant == merchant)
            #expect(expense.category == "Top-up")
            #expect(expense.amountInCents == 20_000)
            #expect(ExpenseRow.subtitle(for: expense).hasPrefix("Top-up · Card"))
            #expect(expense.latitude == nil)
            #expect(expense.longitude == nil)
            #expect(expense.locationAccuracy == nil)
            #expect(expense.locationCapturedAt == nil)
            let store = SplitStore(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
            let month = expenses.filter { sameMonth($0.date, as: date) }
            #expect(month.reduce(0) { $0 + $1.countedCents(store) } == 0)
            #expect(MonthlyBreakdownView.spending(in: date, from: expenses).isEmpty)
        }
    }

    @Test("Purchases and MTR fares from Octopus itself still count")
    func octopusSpending() throws {
        try withImports { context in
            for subtitle in ["HK$45.00 Purchase", "HK$12.40 for Train"] {
                _ = try PaymentImportService.record(
                    title: "Octopus", subtitle: subtitle, body: "Your new balance is HK$100.00.",
                    date: Date(), context: context
                )
            }
            let expenses = try context.fetch(FetchDescriptor<CentreExpense>())
            #expect(expenses.count == 2)
            #expect(expenses.first { $0.merchant == "Octopus purchase" }?.category == "Needs details")
            #expect(expenses.first { $0.merchant == "MTR" }?.category == "Transport")
            let store = SplitStore(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
            #expect(expenses.reduce(0) { $0 + $1.countedCents(store) } == 5_740)
        }
    }

    @Test("Even a linked split contributes zero until the category changes")
    func splitTopUp() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SplitStore(folder: folder)
        let expense = CentreExpense(amountInCents: 20_000, merchant: "Wallet", category: "Top-up",
                                    paymentMethod: "Credit card", date: Date())
        #expect(expense.countedCents(store) == 0)
        let group = store.createGroup(name: "Trip", myName: "Me", guests: ["Ann"])
        let me = try #require(store.me(in: group))
        let members = try #require(store.groups[group]?.members.keys)
        let shared = SplitExpense(
            title: "Wallet", amountCents: expense.amountInCents, paidBy: me, splitType: .equal,
            shares: members.map { SplitShare(memberID: $0, value: 1) }
        )
        store.save(shared, in: group)
        expense.splitGroupID = group.uuidString
        expense.splitExpenseID = shared.id.uuidString
        #expect(expense.countedCents(store) == 0)
        expense.category = "Transfer"
        #expect(expense.countedCents(store) == 10_000)
        #expect(MonthlyBudgetEditor.averageInputs([expense]).first?.cents == 20_000)
    }

    @Test("Budget averages and place visits exclude manual top-ups, including in Other")
    func spendingInputs() throws {
        let date = Date()
        let nextMonth = try #require(Calendar.current.date(byAdding: .month, value: 1, to: date))
        let shops = (1...9).map { index in
            CentreExpense(amountInCents: index * 100, merchant: "Shop \(index)", category: "Food",
                          paymentMethod: "Cash", date: date)
        }
        let topUp = CentreExpense(amountInCents: 20_000, merchant: "Shop 1", category: "Top-up",
                                  paymentMethod: "Credit card", date: date)
        let expenses = shops + [topUp]
        let inputs = MonthlyBudgetEditor.averageInputs(expenses)
        #expect(inputs.count == 9)
        #expect(MonthlyBudget.recentAverage(of: inputs, before: nextMonth) == 4_500)

        let spending = MonthlyBreakdownView.spending(in: date, from: expenses)
        #expect(spending == shops)
        let places = PlaceRanking.rank(spending.map { ($0.merchant, $0.amountInCents) })
        let other = try #require(PlaceRanking.bubbles(from: places).last)
        #expect(other.name == "Other")
        #expect(other.cents == 300)
        #expect(other.count == 2)
    }
}
