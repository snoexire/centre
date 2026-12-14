import Foundation
import SwiftData
import Testing
@testable import Centre

@MainActor
final class CardApprovalFixture {
    let container: ModelContainer
    let context: ModelContext
    let source: PaymentSourceSettings
    let event: PaymentImportEvent
    let paymentDate = Date(timeIntervalSince1970: 1_700_000_000)
    let locationCapturedAt = Date(timeIntervalSince1970: 1_700_000_025)

    init(includeEvent: Bool = true, removed: Bool = false) throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(
            for: CentreExpense.self,
            PaymentImportEvent.self,
            PaymentSourceSettings.self,
            configurations: configuration
        )
        context = ModelContext(container)
        source = PaymentSourceSettings(
            notificationLabel: "Test Bank",
            paymentType: "Credit card"
        )
        source.id = "test-card-id"
        source.discoveryNotificationAttempted = true
        source.isRemoved = removed
        context.insert(source)
        event = Self.makeEvent(
            id: "waiting-event",
            fingerprint: "waiting-fingerprint",
            amount: 2580,
            merchant: "Campus Cafe",
            sourceNormalizedLabel: source.normalizedLabel,
            paymentDate: paymentDate,
            locationCapturedAt: locationCapturedAt
        )
        if includeEvent {
            context.insert(event)
            source.pendingPaymentEventID = event.id
        }
        try context.save()
    }

    var candidate: CardApprovalCandidate {
        PaymentImportService.approvalCandidate(
            for: source,
            waitingEvents: [event]
        )
    }

    func fetchSource() throws -> PaymentSourceSettings {
        let sourceID = source.id
        let observer = ModelContext(container)
        var request = FetchDescriptor<PaymentSourceSettings>(
            predicate: #Predicate { source in source.id == sourceID }
        )
        request.fetchLimit = 1
        return try #require(try observer.fetch(request).first)
    }

    func makeEvent(
        id: String,
        fingerprint: String,
        amount: Int,
        merchant: String
    ) -> PaymentImportEvent {
        Self.makeEvent(
            id: id,
            fingerprint: fingerprint,
            amount: amount,
            merchant: merchant,
            sourceNormalizedLabel: source.normalizedLabel,
            paymentDate: paymentDate,
            locationCapturedAt: locationCapturedAt
        )
    }

    private static func makeEvent(
        id: String,
        fingerprint: String,
        amount: Int,
        merchant: String,
        sourceNormalizedLabel: String,
        paymentDate: Date,
        locationCapturedAt: Date
    ) -> PaymentImportEvent {
        let event = PaymentImportEvent(
            fingerprint: fingerprint,
            notificationDate: paymentDate,
            source: "walletAutomation"
        )
        event.id = id
        event.status = "awaitingSourceApproval"
        event.parserID = "card.hkd.title-subtitle-amount.v1"
        event.paymentSourceNormalizedLabel = sourceNormalizedLabel
        event.parsedAmountInCents = amount
        event.parsedCurrencyCode = "HKD"
        event.parsedMerchant = merchant
        event.parsedCategory = "Food"
        event.parsedPaymentMethod = "Credit card"
        event.parsedLatitude = 22.4189
        event.parsedLongitude = 114.2104
        event.parsedLocationAccuracy = 8
        event.parsedLocationCapturedAt = locationCapturedAt
        return event
    }
}

@MainActor
final class RepositoryFixture {
    let container: ModelContainer
    let appContext: ModelContext
    let expense: CentreExpense
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let locationCapturedAt = Date(timeIntervalSince1970: 1_700_000_100)

    init() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(
            for: CentreExpense.self,
            PaymentImportEvent.self,
            PaymentSourceSettings.self,
            configurations: configuration
        )
        appContext = ModelContext(container)

        expense = CentreExpense(
            amountInCents: 1234,
            merchant: "Original Merchant",
            category: "Food",
            paymentMethod: "Octopus",
            date: date
        )
        expense.notificationID = "expense-for-repository-tests"
        expense.latitude = 22.4189
        expense.longitude = 114.2104
        expense.locationAccuracy = 7.5
        expense.locationCapturedAt = locationCapturedAt
        appContext.insert(expense)
        try appContext.save()
    }
}
