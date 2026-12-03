import Foundation
import SwiftData
import CryptoKit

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

@MainActor
enum PaymentImportService {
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

        do {
            try context.transaction {
                result = try approveWithinTransaction(
                    candidate,
                    context: context
                )
            }
        } catch {
            context.rollback()
            throw error
        }

        guard let result else {
            throw CardApprovalError.missingResult
        }
        return result
    }

    private static func approveWithinTransaction(
        _ candidate: CardApprovalCandidate,
        context: ModelContext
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
                currentEvent.parsedAmountInCents = nil
                currentEvent.parsedCurrencyCode = nil
                currentEvent.parsedMerchant = nil
                currentEvent.parsedCategory = nil
                currentEvent.parsedPaymentMethod = nil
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

        let known = CampusMerchantAliases.autoClassification(for: payment.merchant)

        let expense = CentreExpense(
            amountInCents: payment.amountInCents,
            merchant: known?.merchant ?? payment.merchant,
            category: known?.category
                ?? GroceryMerchantCategory.category(for: payment.merchant)
                ?? payment.category ?? "Needs details",
            paymentMethod: payment.paymentMethod,
            date: payment.date
        )
        expense.latitude = payment.latitude
        expense.longitude = payment.longitude
        expense.locationAccuracy = payment.locationAccuracy
        expense.locationCapturedAt = payment.locationCapturedAt
        context.insert(expense)

        event.status = "recorded"
        event.linkedExpenseID = expense.notificationID
        event.processingNote = "Expense saved after card approval."
        source.pendingPaymentEventID = nil
        return .recorded
    }

    private static func fetchEvent(
        id: String,
        context: ModelContext
    ) throws -> PaymentImportEvent? {
        var request = FetchDescriptor<PaymentImportEvent>(
            predicate: #Predicate { event in event.id == id }
        )
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    private static func waitingPayment(
        from event: PaymentImportEvent
    ) -> WaitingCardPayment? {
        guard event.status == "awaitingSourceApproval",
              let amount = event.parsedAmountInCents,
              amount > 0,
              event.parsedCurrencyCode == "HKD",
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
            currencyCode: "HKD",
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

    static func record(
        title: String,
        subtitle: String,
        body: String,
        date: Date,
        source: String = "unknown",
        latitude: Double? = nil,
        longitude: Double? = nil,
        accuracy: Double? = nil
    ) throws -> String {
        let context = ModelContext(CentreDataStore.container)
        return try record(
            title: title,
            subtitle: subtitle,
            body: body,
            date: date,
            source: source,
            latitude: latitude,
            longitude: longitude,
            accuracy: accuracy,
            context: context
        )
    }

    // The production entry point above retains its contract. An explicit context
    // lets tests exercise this same recording path with an isolated in-memory store.
    static func record(
        title: String,
        subtitle: String,
        body: String,
        date: Date,
        source: String = "unknown",
        latitude: Double? = nil,
        longitude: Double? = nil,
        accuracy: Double? = nil,
        context: ModelContext
    ) throws -> String {
        context.autosaveEnabled = false

        // Card payments join the existing save path only when enabled.
        var parsedCardPayment: WalletNotificationRouter.Payment?

        let cleanTitle = title.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        let isOctopus =
            cleanTitle.caseInsensitiveCompare("Octopus")
            == .orderedSame

        if !isOctopus,
           CardNotificationParser.parse(
               title: title,
               subtitle: subtitle,
               body: body,
               date: date,
               paymentMethod: "Other"
           ) != nil {
            let normalizedLabel =
                PaymentSourceSettings.normalize(cleanTitle)

            var request = FetchDescriptor<PaymentSourceSettings>(
                predicate: #Predicate { settings in
                    settings.normalizedLabel == normalizedLabel
                }
            )

            request.fetchLimit = 1

            if let settings = try context.fetch(request).first {
                guard !settings.isRemoved else {
                    return """
                    \(settings.notificationLabel) is not being tracked. \
                    No expense recorded.
                    """
                }

                guard settings.recordingEnabled else {
                    if !settings.hasEverEnabledRecording {
                        guard let payment = CardNotificationParser.parse(
                            title: title,
                            subtitle: subtitle,
                            body: body,
                            date: date,
                            paymentMethod: settings.paymentType
                        ) else {
                            return "Unsupported payment. No expense recorded."
                        }

                        return try retainLatestWaitingPayment(
                            payment,
                            settings: settings,
                            title: title,
                            subtitle: subtitle,
                            body: body,
                            source: source,
                            latitude: latitude,
                            longitude: longitude,
                            accuracy: accuracy,
                            context: context
                        )
                    }

                    return """
                    \(settings.notificationLabel) is switched off. \
                    No expense recorded.
                    """
                }

                parsedCardPayment = CardNotificationParser.parse(
                    title: title,
                    subtitle: subtitle,
                    body: body,
                    date: date,
                    paymentMethod: settings.paymentType
                )

                guard parsedCardPayment != nil else {
                    return """
                    Payment format not supported yet. \
                    No expense recorded.
                    """
                }

                settings.hasEverEnabledRecording = true
                settings.hasReviewedDiscovery = true
            } else {
                let settings = PaymentSourceSettings(
                    notificationLabel: cleanTitle,
                    paymentType: "Other",
                    recordingEnabled: false
                )

                context.insert(settings)

                guard let payment = CardNotificationParser.parse(
                    title: title,
                    subtitle: subtitle,
                    body: body,
                    date: date,
                    paymentMethod: settings.paymentType
                ) else {
                    context.rollback()
                    return "Unsupported payment. No expense recorded."
                }

                return try retainLatestWaitingPayment(
                    payment,
                    settings: settings,
                    title: title,
                    subtitle: subtitle,
                    body: body,
                    source: source,
                    latitude: latitude,
                    longitude: longitude,
                    accuracy: accuracy,
                    context: context
                )
            }
        }
        

        let fingerprint = try makeFingerprint(
            title: title,
            subtitle: subtitle,
            body: body,
            date: date
        )

        var eventRequest = FetchDescriptor<PaymentImportEvent>(
            predicate: #Predicate { event in
                event.fingerprint == fingerprint
            }
        )
        eventRequest.fetchLimit = 1

        if let existing = try context.fetch(eventRequest).first {
            switch existing.status {
            case "recorded":
                return "This notification was already recorded."

            case "ignored":
                return "This notification was already ignored."

            case "needsReview":
                return "This notification is already awaiting review."

            default:
                return "This notification was already received."
            }
        }

        let event = PaymentImportEvent(
            fingerprint: fingerprint,
            notificationDate: date,
            source: source,
            title: title,
            subtitle: subtitle,
            body: body
        )

        let result: WalletNotificationRouter.Result

        if let payment = parsedCardPayment {
            result = .payment(payment)
        } else {
            result = WalletNotificationRouter.parse(
                title: title,
                subtitle: subtitle,
                body: body,
                date: date
            )
        }

        let message: String

        switch result {
        case .ignored(.journeyInProgress):
            event.status = "ignored"
            event.parserID = "octopus.en.v1"
            event.processingNote = "Journey in progress; no charge recorded."

            message = "Journey in progress. No expense recorded."

        case .unsupported:
            event.status = "needsReview"
            event.processingNote = "Unsupported notification format."

            message = "Payment format not supported yet. No expense recorded."

        case .payment(let payment):
            guard payment.currencyCode == "HKD" else {
                event.status = "needsReview"
                event.parserID = payment.parserID
                event.processingNote = "Currency is not supported yet."

                context.insert(event)

                do {
                    try context.save()
                } catch {
                    context.rollback()
                    throw error
                }

                return "Currency not supported yet. No expense recorded."
            }

            // Compatibility with imports saved before
            // PaymentImportEvent was introduced.
            var legacyRequest = FetchDescriptor<CentreExpense>(
                predicate: #Predicate { expense in
                    expense.notificationID == fingerprint
                }
            )
            legacyRequest.fetchLimit = 1

            if let existing = try context.fetch(legacyRequest).first {
                event.status = "recorded"
                event.parserID = payment.parserID
                event.linkedExpenseID = existing.notificationID
                event.processingNote = "Linked to an earlier import."

                message = "This notification was already recorded."
            } else if parsedCardPayment != nil,
                      CampusMerchantAliases.isRefundedHold(
                          merchant: payment.merchant,
                          amountInCents: payment.amountInCents
                      ) {
                event.status = "ignored"
                event.parserID = payment.parserID
                event.processingNote = "Refundable card deposit; no charge recorded."

                message = "Card deposit that is refunded later. No expense recorded."
            } else {
                // Recognised card merchants are logged straight away.
                let known = parsedCardPayment == nil
                    ? nil
                    : CampusMerchantAliases.autoClassification(for: payment.merchant)

                let expense = CentreExpense(
                    amountInCents: payment.amountInCents,
                    merchant: known?.merchant ?? payment.merchant,
                    category: parsedCardPayment == nil
                        ? payment.category
                        : (known?.category
                            ?? GroceryMerchantCategory.category(for: payment.merchant)
                            ?? payment.category),
                    paymentMethod: payment.paymentMethod,
                    date: payment.date
                )
                if let latitude, let longitude {
                    expense.latitude = latitude
                    expense.longitude = longitude
                    expense.locationAccuracy = accuracy
                    expense.locationCapturedAt = Date()
                }
                context.insert(expense)

                event.status = "recorded"
                event.parserID = payment.parserID
                event.linkedExpenseID = expense.notificationID
                event.processingNote = "Expense saved."

                message = "Payment saved in Centre."
            }
        }

        context.insert(event)

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }

        return message
    }
    
    private static func retainLatestWaitingPayment(
        _ payment: WalletNotificationRouter.Payment,
        settings: PaymentSourceSettings,
        title: String,
        subtitle: String,
        body: String,
        source: String,
        latitude: Double?,
        longitude: Double?,
        accuracy: Double?,
        context: ModelContext
    ) throws -> String {
        do {
            let fingerprint = try makeFingerprint(
                title: title,
                subtitle: subtitle,
                body: body,
                date: payment.date
            )

            var duplicateRequest =
                FetchDescriptor<PaymentImportEvent>(
                    predicate: #Predicate { event in
                        event.fingerprint == fingerprint
                    }
                )

            duplicateRequest.fetchLimit = 1

            if let existing = try context.fetch(
                duplicateRequest
            ).first {
                if existing.status == "recorded" {
                    return "This notification was already recorded."
                }

                if existing.status == "awaitingSourceApproval" {
                    return """
                    This payment is already waiting for review. \
                    No expense recorded.
                    """
                }

                return """
                This notification was already received. \
                No expense recorded.
                """
            }

            if let pendingID = settings.pendingPaymentEventID {
                var pendingRequest =
                    FetchDescriptor<PaymentImportEvent>(
                        predicate: #Predicate { event in
                            event.id == pendingID
                        }
                    )

                pendingRequest.fetchLimit = 1

                if let previous = try context.fetch(
                    pendingRequest
                ).first,
                   previous.status == "awaitingSourceApproval" {
                    // An older, delayed input must not replace
                    // a more recent waiting payment.
                    if previous.notificationDate > payment.date {
                        return """
                        A newer payment is already waiting for review. \
                        No expense recorded.
                        """
                    }

                    previous.status = "superseded"
                    previous.processingNote =
                        "Replaced by a newer waiting payment."

                    previous.parsedAmountInCents = nil
                    previous.parsedCurrencyCode = nil
                    previous.parsedMerchant = nil
                    previous.parsedCategory = nil
                    previous.parsedPaymentMethod = nil
                    previous.parsedLatitude = nil
                    previous.parsedLongitude = nil
                    previous.parsedLocationAccuracy = nil
                    previous.parsedLocationCapturedAt = nil

                    previous.rawTitle = nil
                    previous.rawSubtitle = nil
                    previous.rawBody = nil
                    previous.rawTextExpiresAt = nil
                }
            }

            // Raw text is not needed for waiting-payment review.
            let event = PaymentImportEvent(
                fingerprint: fingerprint,
                notificationDate: payment.date,
                source: source,
                title: "",
                subtitle: "",
                body: ""
            )

            event.status = "awaitingSourceApproval"
            event.parserID = payment.parserID
            event.processingNote =
                "Latest payment waiting for card-label approval."

            event.paymentSourceNormalizedLabel =
                settings.normalizedLabel

            event.parsedAmountInCents = payment.amountInCents
            event.parsedCurrencyCode = payment.currencyCode
            event.parsedMerchant = payment.merchant
            event.parsedCategory = payment.category
            event.parsedPaymentMethod = payment.paymentMethod
            if let latitude, let longitude {
                event.parsedLatitude = latitude
                event.parsedLongitude = longitude
                event.parsedLocationAccuracy = accuracy
                event.parsedLocationCapturedAt = Date()
            }

            event.rawTitle = nil
            event.rawSubtitle = nil
            event.rawBody = nil
            event.rawTextExpiresAt = nil

            context.insert(event)
            settings.pendingPaymentEventID = event.id

            let shouldNotify =
                !settings.discoveryNotificationAttempted
                && !settings.hasReviewedDiscovery
                && !settings.isRemoved

            if shouldNotify {
                settings.discoveryNotificationAttempted = true
            }

            // Save the label, waiting payment, and notification-attempt flag
            // before asking the notification system to schedule anything.
            try context.save()

            if shouldNotify {
                CardDiscoveryNotifications.schedule(
                    sourceID: settings.id,
                    label: settings.notificationLabel
                )
                CaptureLogRecorder.discoveryNotificationRequested = true
            }

            return """
            Latest \(settings.notificationLabel) payment saved for review. \
            No expense added to spending.
            """
        } catch {
            context.rollback()
            throw error
        }
    }

    static func removeSource(
        _ settings: PaymentSourceSettings,
        context: ModelContext
    ) throws {
        do {
            if let pendingID = settings.pendingPaymentEventID {
                var request = FetchDescriptor<PaymentImportEvent>(
                    predicate: #Predicate { event in
                        event.id == pendingID
                    }
                )
                request.fetchLimit = 1

                if let event = try context.fetch(request).first,
                   event.status == "awaitingSourceApproval" {
                    event.status = "ignored"
                    event.processingNote =
                        "Waiting payment discarded when label was removed."

                    event.parsedAmountInCents = nil
                    event.parsedCurrencyCode = nil
                    event.parsedMerchant = nil
                    event.parsedCategory = nil
                    event.parsedPaymentMethod = nil

                    event.rawTitle = nil
                    event.rawSubtitle = nil
                    event.rawBody = nil
                    event.rawTextExpiresAt = nil
                }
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
    
    private static func makeFingerprint(
        title: String,
        subtitle: String,
        body: String,
        date: Date
    ) throws -> String {
        let fields = [
            title,
            subtitle,
            body,
            String(date.timeIntervalSince1970)
        ]

        let encoded = try JSONEncoder().encode(fields)
        let digest = SHA256.hash(data: encoded)

        return "octopus-" + digest.map {
            String(format: "%02x", $0)
        }
        .joined()
    }
}
