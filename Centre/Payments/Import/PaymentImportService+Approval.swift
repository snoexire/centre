import Foundation
import SwiftData

struct WaitingCardPayment: Hashable, Identifiable {
    let id: String
    let fingerprint: String
    let amountInCents: Int
    let currencyCode: String
    let merchant: String
    let category: String?
    let paymentMethod: String
    let date: Date
    let latitude: Double?
    let longitude: Double?
    let locationAccuracy: Double?
    let locationCapturedAt: Date?
}

struct CardApprovalCandidate: Hashable, Identifiable {
    var id: String { sourceID }
    let sourceID: String
    let sourceLabel: String
    let expectedPendingEventID: String?
    let payment: WaitingCardPayment?
    let isRemoved: Bool
}

enum CardApprovalResult: Equatable {
    case recorded
    case futureOnly
    case alreadyRecorded
    case requiresReconfirmation(CardApprovalCandidate)
}

enum CardApprovalError: LocalizedError {
    case sourceNotFound
    case missingResult

    var errorDescription: String? {
        switch self {
        case .sourceNotFound:
            "This detected card is no longer available. Close and reopen the card list."
        case .missingResult:
            "The card approval did not complete. Please try again."
        }
    }
}

// Approving a new card label and recording the payment that waited for it.
extension PaymentImportService {
    static func approvalCandidate(
        for source: PaymentSourceSettings,
        waitingEvents: [PaymentImportEvent]
    ) -> CardApprovalCandidate {
        let event = waitingEvents.first {
            $0.id == source.pendingPaymentEventID
        }
        return CardApprovalCandidate(
            sourceID: source.id,
            sourceLabel: source.notificationLabel,
            expectedPendingEventID: source.pendingPaymentEventID,
            payment: source.isRemoved ? nil : event.flatMap(waitingPayment),
            isRemoved: source.isRemoved
        )
    }

    static func approve(
        _ candidate: CardApprovalCandidate
    ) throws -> CardApprovalResult {
        try approve(candidate, container: CentreDataStore.container)
    }

    static func approve(
        _ candidate: CardApprovalCandidate,
        container: ModelContainer
    ) throws -> CardApprovalResult {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        return try approve(candidate, context: context)
    }

    static func approve(
        _ candidate: CardApprovalCandidate,
        context: ModelContext
    ) throws -> CardApprovalResult {
        var result: CardApprovalResult?
        var savedCard: CentreExpense?

        do {
            try context.transaction {
                result = try approveWithinTransaction(
                    candidate,
                    context: context,
                    savedCard: &savedCard
                )
            }
        } catch {
            context.rollback()
            throw error
        }

        guard let result else {
            throw CardApprovalError.missingResult
        }
        if let savedCard { BrandSpots.learn(from: savedCard) }
        if savedCard?.latitude != nil { PlaceFill.afterImport(in: context) }
        return result
    }

    static func approveWithinTransaction(
        _ candidate: CardApprovalCandidate,
        context: ModelContext,
        savedCard: inout CentreExpense?
    ) throws -> CardApprovalResult {
        let sourceID = candidate.sourceID
        var sourceRequest = FetchDescriptor<PaymentSourceSettings>(
            predicate: #Predicate { source in
                source.id == sourceID
            }
        )
        sourceRequest.fetchLimit = 1
        guard let source = try context.fetch(sourceRequest).first else {
            throw CardApprovalError.sourceNotFound
        }

        if let eventID = candidate.expectedPendingEventID,
           let requestedEvent = try fetchEvent(id: eventID, context: context),
           requestedEvent.status == "recorded",
           requestedEvent.linkedExpenseID != nil {
            return .alreadyRecorded
        }

        let currentEvent = try source.pendingPaymentEventID.flatMap {
            try fetchEvent(id: $0, context: context)
        }
        let currentPayment = source.isRemoved
            ? nil
            : currentEvent.flatMap(waitingPayment)

        guard source.pendingPaymentEventID == candidate.expectedPendingEventID,
              source.isRemoved == candidate.isRemoved,
              currentPayment == candidate.payment else {
            return .requiresReconfirmation(
                CardApprovalCandidate(
                    sourceID: source.id,
                    sourceLabel: source.notificationLabel,
                    expectedPendingEventID: source.pendingPaymentEventID,
                    payment: currentPayment,
                    isRemoved: source.isRemoved
                )
            )
        }

        source.isRemoved = false
        source.recordingEnabled = true
        source.hasReviewedDiscovery = true
        source.hasEverEnabledRecording = true
        source.discoveryNotificationAttempted = true

        if candidate.payment == nil || currentEvent == nil {
            if let currentEvent,
               currentEvent.status == "awaitingSourceApproval" {
                currentEvent.status = "ignored"
                currentEvent.processingNote = "No valid payment was available to record."
                currentEvent.clearPaymentDetails()
            }
            source.pendingPaymentEventID = nil
            return .futureOnly
        }

        guard let payment = candidate.payment,
              let event = currentEvent else {
            throw CardApprovalError.missingResult
        }

        let fingerprint = payment.fingerprint
        var duplicateRequest = FetchDescriptor<CentreExpense>(
            predicate: #Predicate { expense in
                expense.notificationID == fingerprint
            }
        )
        duplicateRequest.fetchLimit = 1
        if let existing = try context.fetch(duplicateRequest).first {
            event.status = "recorded"
            event.linkedExpenseID = existing.notificationID
            event.processingNote = "Linked to an earlier import."
            source.pendingPaymentEventID = nil
            return .alreadyRecorded
        }

        let topUp = TopUpMerchants.classification(for: payment.merchant)
        let known = topUp
            ?? CampusMerchantAliases.autoClassification(for: payment.merchant)
            ?? LearnedPlaces.spotClassification(
                merchant: payment.merchant,
                latitude: payment.latitude,
                longitude: payment.longitude,
                accuracy: payment.locationAccuracy
            )

        let expense = CentreExpense(
            amountInCents: payment.currencyCode == "HKD" ? payment.amountInCents : 0,
            merchant: known?.merchant ?? payment.merchant,
            category: known?.category
                ?? GroceryMerchantCategory.category(for: payment.merchant)
                ?? payment.category ?? "Needs details",
            // The type chosen in Card setup, which may differ from the
            // one guessed when the payment first arrived.
            paymentMethod: source.paymentType == "Other" ? payment.paymentMethod : source.paymentType,
            date: payment.date
        )
        expense.paymentSourceLabel = source.normalizedLabel
        markForeign(expense, minor: payment.amountInCents, currency: payment.currencyCode)
        if topUp == nil, !CampusMerchantAliases.isOnline(merchant: payment.merchant) {
            expense.latitude = payment.latitude
            expense.longitude = payment.longitude
            expense.locationAccuracy = payment.locationAccuracy
            expense.locationCapturedAt = payment.locationCapturedAt
        }
        context.insert(expense)
        if topUp == nil { savedCard = expense }

        event.status = "recorded"
        event.linkedExpenseID = expense.notificationID
        event.processingNote = "Expense saved after card approval."
        source.pendingPaymentEventID = nil
        return .recorded
    }

    static func fetchSource(
        normalizedLabel: String,
        context: ModelContext
    ) throws -> PaymentSourceSettings? {
        var request = FetchDescriptor<PaymentSourceSettings>(
            predicate: #Predicate { source in source.normalizedLabel == normalizedLabel }
        )
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    static func fetchEvent(
        id: String,
        context: ModelContext
    ) throws -> PaymentImportEvent? {
        var request = FetchDescriptor<PaymentImportEvent>(
            predicate: #Predicate { event in event.id == id }
        )
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    static func waitingPayment(
        from event: PaymentImportEvent
    ) -> WaitingCardPayment? {
        guard event.status == "awaitingSourceApproval",
              let amount = event.parsedAmountInCents,
              amount > 0,
              let currency = event.parsedCurrencyCode,
              currency == "HKD" || Money.currencies.contains(currency),
              let merchant = event.parsedMerchant?.trimmingCharacters(
                in: .whitespacesAndNewlines
              ),
              !merchant.isEmpty,
              let paymentMethod = event.parsedPaymentMethod,
              !paymentMethod.isEmpty else {
            return nil
        }
        return WaitingCardPayment(
            id: event.id,
            fingerprint: event.fingerprint,
            amountInCents: amount,
            currencyCode: currency,
            merchant: merchant,
            category: event.parsedCategory,
            paymentMethod: paymentMethod,
            date: event.notificationDate,
            latitude: event.parsedLatitude,
            longitude: event.parsedLongitude,
            locationAccuracy: event.parsedLocationAccuracy,
            locationCapturedAt: event.parsedLocationCapturedAt
        )
    }

    static func removeSource(
        _ settings: PaymentSourceSettings,
        context: ModelContext
    ) throws {
        do {
            if let pendingID = settings.pendingPaymentEventID,
               let event = try fetchEvent(id: pendingID, context: context),
               event.status == "awaitingSourceApproval" {
                event.status = "ignored"
                event.processingNote =
                    "Waiting payment discarded when label was removed."
                event.clearPaymentDetails()
            }

            settings.pendingPaymentEventID = nil
            settings.recordingEnabled = false
            settings.isRemoved = true
            settings.hasReviewedDiscovery = true
            settings.discoveryNotificationAttempted = true

            try context.save()
        } catch {
            context.rollback()
            throw error
        }

        CardDiscoveryNotifications.clear(sourceID: settings.id)
    }
}
