import Foundation
import SwiftData
import Testing
@testable import Centre

// The App Intent accepts input from any Shortcut, so the import path must
// reject input that no real Wallet notification would produce.
@Suite("Untrusted payment input")
@MainActor
struct ImportInputSecurityTests {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("Oversized notification text is rejected without saving anything")
    func oversizedText() throws {
        let context = try makeContext()
        let message = try PaymentImportService.record(
            title: "Octopus",
            subtitle: "HK$10.00 Purchase",
            body: String(repeating: "A", count: PaymentImportService.maximumFieldLength + 1),
            date: date,
            context: context
        )
        #expect(message.contains("too long"))
        #expect(try context.fetch(FetchDescriptor<PaymentImportEvent>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<CentreExpense>()).isEmpty)
    }

    @Test("Payments dated in the future are rejected")
    func futureDate() throws {
        let context = try makeContext()
        let message = try PaymentImportService.record(
            title: "Octopus",
            subtitle: "HK$10.00 Purchase",
            body: "Your new balance is HK$100.00.",
            date: Date().addingTimeInterval(7 * 24 * 60 * 60),
            context: context
        )
        #expect(message.contains("future"))
        #expect(try context.fetch(FetchDescriptor<CentreExpense>()).isEmpty)
    }

    @Test("Invalid coordinates are dropped but the payment is still saved",
          arguments: [
            (91.0, 114.2, 10.0),
            (22.4, 181.0, 10.0),
            (22.4, 114.2, -1.0),
            (22.4, 114.2, Double.nan)
          ])
    func invalidLocation(_ location: (Double, Double, Double)) throws {
        let context = try makeContext()
        let message = try PaymentImportService.record(
            title: "Octopus",
            subtitle: "HK$10.00 Purchase",
            body: "Your new balance is HK$100.00.",
            date: date,
            latitude: location.0,
            longitude: location.1,
            accuracy: location.2,
            context: context
        )
        #expect(message == "Payment saved in Centre.")
        let expense = try #require(context.fetch(FetchDescriptor<CentreExpense>()).first)
        #expect(expense.latitude == nil)
        #expect(expense.longitude == nil)
        #expect(expense.locationAccuracy == nil)
    }

    @Test("Raw notification text is not stored")
    func noRawText() throws {
        let context = try makeContext()
        _ = try PaymentImportService.record(
            title: "Octopus",
            subtitle: "HK$10.00 Purchase",
            body: "Your new balance is HK$100.00.",
            date: date,
            context: context
        )
        let event = try #require(context.fetch(FetchDescriptor<PaymentImportEvent>()).first)
        #expect(event.rawTitle == nil)
        #expect(event.rawSubtitle == nil)
        #expect(event.rawBody == nil)
    }

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: CentreExpense.self,
            PaymentImportEvent.self,
            PaymentSourceSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        return ModelContext(container)
    }
}
