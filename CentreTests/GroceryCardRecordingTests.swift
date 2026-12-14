import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("Grocery categories at card expense creation")
@MainActor
struct GroceryCardRecordingTests {
    @Test("Approved recording and pending approval use the same category without rewriting parser snapshots",
          arguments: ["ParknShop", "Park n Shops", "Fusion", "Kmart", "7-Eleven", "Circle K", "Lucky Stationery"])
    func cardCreationCategories(merchant: String) throws {
        // Synthetic notifications use the parser's existing title/subtitle/HK$ body
        // shape. They are not evidence of a live bank notification format.
        for alreadyApproved in [true, false] {
            let fixture = try CardApprovalFixture(includeEvent: false)
            fixture.source.recordingEnabled = alreadyApproved
            fixture.source.hasEverEnabledRecording = alreadyApproved
            try fixture.context.save()
            let subtitle = " \t\(merchant) \n"
            let parsed = try #require(CardNotificationParser.parse(
                title: fixture.source.notificationLabel,
                subtitle: subtitle,
                body: "HK$25.80",
                date: fixture.paymentDate,
                paymentMethod: "Credit card"
            ))
            #expect(parsed.merchant == merchant)
            #expect(parsed.category == "Needs details")

            _ = try PaymentImportService.record(
                title: fixture.source.notificationLabel,
                subtitle: subtitle,
                body: "HK$25.80",
                date: fixture.paymentDate,
                source: "synthetic-test",
                context: fixture.context
            )

            var candidate: CardApprovalCandidate?
            if !alreadyApproved {
                #expect(try fixture.context.fetch(FetchDescriptor<CentreExpense>()).isEmpty)
                let events = try fixture.context.fetch(FetchDescriptor<PaymentImportEvent>())
                let waiting = try #require(events.first)
                #expect(waiting.parsedCategory == "Needs details")
                #expect(waiting.parsedMerchant == merchant)
                let reviewed = PaymentImportService.approvalCandidate(
                    for: fixture.source,
                    waitingEvents: events
                )
                candidate = reviewed
                #expect(reviewed.payment?.category == "Needs details")
                #expect(try PaymentImportService.approve(reviewed, container: fixture.container) == .recorded)
            }

            let observer = ModelContext(fixture.container)
            let expenses = try observer.fetch(FetchDescriptor<CentreExpense>())
            let expense = try #require(expenses.first)
            #expect(expenses.count == 1)
            #expect(expense.merchant == merchant)
            #expect(expense.category == (merchant == "Lucky Stationery" ? "Needs details" : "Groceries"))
            #expect(expense.amountInCents == 2580)
            #expect(expense.paymentMethod == "Credit card")
            #expect(expense.date == fixture.paymentDate)
            #expect(expense.latitude == nil)
            #expect(expense.longitude == nil)

            // A later explicit edit must survive both notification replay and approval replay.
            expense.category = "Health"
            try observer.save()
            _ = try PaymentImportService.record(
                title: fixture.source.notificationLabel,
                subtitle: subtitle,
                body: "HK$25.80",
                date: fixture.paymentDate,
                context: ModelContext(fixture.container)
            )
            if let candidate {
                #expect(try PaymentImportService.approve(candidate, container: fixture.container) == .alreadyRecorded)
            }
            let final = try ModelContext(fixture.container).fetch(FetchDescriptor<CentreExpense>())
            #expect(final.count == 1)
            #expect(final.first?.category == "Health")
        }
    }

    @Test("Grocery classification cannot bypass a stale pending-payment confirmation")
    func staleGroceryCandidateStillRequiresReview() throws {
        let fixture = try CardApprovalFixture()
        fixture.event.parsedMerchant = "ParknShop"
        try fixture.context.save()
        let reviewed = fixture.candidate
        fixture.event.parsedMerchant = "Fusion"
        try fixture.context.save()
        let result = try PaymentImportService.approve(reviewed, container: fixture.container)
        guard case .requiresReconfirmation(let refreshed) = result else {
            Issue.record("Expected a changed merchant to require another explicit confirmation")
            return
        }
        #expect(refreshed.payment?.merchant == "Fusion")
        #expect(refreshed.payment?.category == "Food")
        #expect(try ModelContext(fixture.container).fetch(FetchDescriptor<CentreExpense>()).isEmpty)
        #expect(try PaymentImportService.approve(refreshed, container: fixture.container) == .recorded)
        let saved = try ModelContext(fixture.container).fetch(FetchDescriptor<CentreExpense>())
        #expect(saved.first?.category == "Groceries")
    }

    @Test("Legacy duplicate approval links an existing expense without rewriting its category")
    func groceryLegacyDuplicatePreservesCategory() throws {
        let fixture = try CardApprovalFixture()
        fixture.event.parsedMerchant = "ParknShop"
        let existing = CentreExpense(
            amountInCents: 2580,
            merchant: "ParknShop",
            category: "Shopping",
            paymentMethod: "Credit card",
            date: fixture.paymentDate
        )
        existing.notificationID = fixture.event.fingerprint
        fixture.context.insert(existing)
        try fixture.context.save()
        #expect(try PaymentImportService.approve(fixture.candidate, container: fixture.container) == .alreadyRecorded)
        let saved = try ModelContext(fixture.container).fetch(FetchDescriptor<CentreExpense>())
        #expect(saved.count == 1)
        #expect(saved.first?.category == "Shopping")
    }

    @Test("Octopus purchase, train and ignored-journey paths retain their existing behavior")
    func octopusRecordingIsUnchanged() throws {
        let fixture = try CardApprovalFixture(includeEvent: false)
        let cases: [(subtitle: String, category: String?)] = [
            ("HK$25.80 Purchase", "Needs details"),
            ("HK$12.50 for Train", "Transport"),
            ("Trip in Progress", nil)
        ]
        for (index, item) in cases.enumerated() {
            _ = try PaymentImportService.record(
                title: "Octopus",
                subtitle: item.subtitle,
                body: "ParknShop",
                date: fixture.paymentDate.addingTimeInterval(Double(index)),
                context: fixture.context
            )
        }
        let expenses = try fixture.context.fetch(FetchDescriptor<CentreExpense>())
        #expect(expenses.count == 2)
        #expect(Set(expenses.map(\.category)) == Set(["Needs details", "Transport"]))
        #expect(expenses.allSatisfy { $0.paymentMethod == "Octopus" })
        let events = try fixture.context.fetch(FetchDescriptor<PaymentImportEvent>())
        #expect(events.filter { $0.status == "ignored" }.count == 1)
    }
}
