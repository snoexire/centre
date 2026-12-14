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

        let known = CampusMerchantAliases.autoClassification(for: payment.merchant)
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
        if !CampusMerchantAliases.isOnline(merchant: payment.merchant) {
            expense.latitude = payment.latitude
            expense.longitude = payment.longitude
            expense.locationAccuracy = payment.locationAccuracy
            expense.locationCapturedAt = payment.locationCapturedAt
        }
        context.insert(expense)

        event.status = "recorded"
        event.linkedExpenseID = expense.notificationID
        event.processingNote = "Expense saved after card approval."
        source.pendingPaymentEventID = nil
        return .recorded
    }

    private static func fetchSource(
        normalizedLabel: String,
        context: ModelContext
    ) throws -> PaymentSourceSettings? {
        var request = FetchDescriptor<PaymentSourceSettings>(
            predicate: #Predicate { source in source.normalizedLabel == normalizedLabel }
        )
        request.fetchLimit = 1
        return try context.fetch(request).first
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
        latitude rawLatitude: Double? = nil,
        longitude rawLongitude: Double? = nil,
        accuracy rawAccuracy: Double? = nil,
        context: ModelContext
    ) throws -> String {
        // Any Shortcut can call the intent, so treat every field as untrusted.
        guard [title, subtitle, body].allSatisfy({ $0.count <= maximumFieldLength }) else {
            return "Notification text is too long. No expense recorded."
        }
        guard date <= Date().addingTimeInterval(maximumFutureInterval) else {
            return "Payment date is in the future. No expense recorded."
        }
        let location = validLocation(
            latitude: rawLatitude,
            longitude: rawLongitude,
            accuracy: rawAccuracy
        )
        let latitude = location?.latitude
        let longitude = location?.longitude
        let accuracy = location?.accuracy

        context.autosaveEnabled = false

        // Card payments join the save path below only when their label is
        // switched on. A label seen for the first time waits for approval.
        var parsedCardPayment: WalletNotificationRouter.Payment?
        var cardLabel: String?

        if let card = CardNotificationParser.parse(
            title: title,
            subtitle: subtitle,
            body: body,
            date: date,
            paymentMethod: "Other"
        ) {
            let label = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let settings = try fetchSource(
                normalizedLabel: PaymentSourceSettings.normalize(label),
                context: context
            ) ?? {
                let newSource = PaymentSourceSettings(
                    notificationLabel: label,
                    paymentType: "Other",
                    recordingEnabled: false
                )
                context.insert(newSource)
                return newSource
            }()
            let payment = card.with(paymentMethod: settings.paymentType)

            guard !settings.isRemoved else {
                return """
                \(settings.notificationLabel) is not being tracked. \
                No expense recorded.
                """
            }

            guard settings.recordingEnabled else {
                guard !settings.hasEverEnabledRecording else {
                    return """
                    \(settings.notificationLabel) is switched off. \
                    No expense recorded.
                    """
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

            settings.hasEverEnabledRecording = true
            settings.hasReviewedDiscovery = true
            parsedCardPayment = payment
            cardLabel = settings.normalizedLabel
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
            source: source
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
        // The payment to tell people about, once it's safely saved.
        var saved: PaymentNotifications.Payment?

        switch result {
        case .ignored(.journeyInProgress):
            event.status = "ignored"
            event.parserID = OctopusNotificationParser.parserID
            event.processingNote = "Journey in progress; no charge recorded."
            // Kept until the fare arrives, so the MTR expense can show
            // where the journey began. Cleared once used.
            if let latitude, let longitude {
                event.parsedLatitude = latitude
                event.parsedLongitude = longitude
                event.parsedLocationAccuracy = accuracy
                event.parsedLocationCapturedAt = Date()
            }

            message = "Journey in progress. No expense recorded."

        case .unsupported:
            event.status = "needsReview"
            event.processingNote = "Unsupported notification format."

            message = "Payment format not supported yet. No expense recorded."

        case .payment(let payment):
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
                      payment.currencyCode == "HKD",
                      CampusMerchantAliases.isRefundedHold(
                          merchant: payment.merchant,
                          amountInCents: payment.amountInCents
                      ) {
                event.status = "ignored"
                event.parserID = payment.parserID
                event.processingNote = "Refundable card deposit; no charge recorded."

                message = "Card deposit that is refunded later. No expense recorded."
            } else {
                // Recognised card merchants, and payments at a spot the user
                // always answers the same way, are logged straight away.
                var known = parsedCardPayment == nil
                    ? nil
                    : CampusMerchantAliases.autoClassification(for: payment.merchant)
                if known == nil, payment.merchant != "MTR",
                   !CampusMerchantAliases.isOnline(merchant: payment.merchant) {
                    known = LearnedPlaces.spotClassification(
                        merchant: payment.merchant,
                        latitude: latitude,
                        longitude: longitude,
                        accuracy: accuracy
                    )
                }

                let expense = CentreExpense(
                    amountInCents: payment.currencyCode == "HKD" ? payment.amountInCents : 0,
                    merchant: known?.merchant ?? payment.merchant,
                    category: parsedCardPayment == nil
                        ? (known?.category ?? payment.category)
                        : (known?.category
                            ?? GroceryMerchantCategory.category(for: payment.merchant)
                            ?? payment.category),
                    paymentMethod: payment.paymentMethod,
                    date: payment.date
                )
                expense.paymentSourceLabel = cardLabel
                markForeign(expense, minor: payment.amountInCents, currency: payment.currencyCode)
                // Online merchants (for example Keeta) have no place,
                // so where the phone was is not saved.
                if let latitude, let longitude,
                   !CampusMerchantAliases.isOnline(merchant: payment.merchant) {
                    expense.latitude = latitude
                    expense.longitude = longitude
                    expense.locationAccuracy = accuracy
                    expense.locationCapturedAt = Date()
                }
                if parsedCardPayment == nil, payment.merchant == "MTR",
                   let start = try takeJourneyStart(before: payment.date, context: context) {
                    expense.journeyStartLatitude = start.latitude
                    expense.journeyStartLongitude = start.longitude
                    expense.journeyStartAccuracy = start.accuracy
                }
                context.insert(expense)
                saved = PaymentNotifications.Payment(
                    id: expense.notificationID,
                    amountInCents: expense.amountInCents,
                    merchant: expense.merchant,
                    latitude: expense.latitude,
                    longitude: expense.longitude,
                    accuracy: expense.locationAccuracy,
                    originalText: expense.originalAmountText,
                    isMTR: parsedCardPayment == nil && payment.merchant == "MTR",
                    journeyStartLatitude: expense.journeyStartLatitude,
                    journeyStartLongitude: expense.journeyStartLongitude
                )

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
        if let saved, notifiesPayments {
            PaymentNotifications.schedule(saved)
        }

        return message
    }

    // A payment in another currency is saved in that currency. Its HK$
    // estimate comes from the day's rate as soon as the phone is online
    // (ForeignRates), so Centre never drops or breaks on a yen payment.
    static func markForeign(_ expense: CentreExpense, minor: Int, currency: String) {
        guard currency != "HKD" else { return }
        expense.originalAmountMinor = minor
        expense.originalCurrency = currency
        expense.rateToHKD = nil
        expense.amountInCents = 0
    }

    // Off in tests, so they don't post notifications.
    static var notifiesPayments = true
    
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

            if let pendingID = settings.pendingPaymentEventID,
               let previous = try fetchEvent(id: pendingID, context: context),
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
                previous.clearPaymentDetails()
            }

            let event = PaymentImportEvent(
                fingerprint: fingerprint,
                notificationDate: payment.date,
                source: source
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
    
    // MARK: - MTR journeys

    // A fare is charged at the exit gate, at most a few hours after entry.
    static let maximumJourneyDuration: TimeInterval = 3 * 60 * 60

    // The entry location for an MTR fare: the latest "Trip in Progress"
    // with a location before the fare. Every saved entry location up to
    // the fare is then cleared, so none is kept longer than needed.
    private static func takeJourneyStart(
        before fareDate: Date,
        context: ModelContext
    ) throws -> (latitude: Double, longitude: Double, accuracy: Double?)? {
        let ignored = "ignored"
        let parserID = OctopusNotificationParser.parserID
        let request = FetchDescriptor<PaymentImportEvent>(
            predicate: #Predicate { event in
                event.status == ignored
                    && event.parserID == parserID
                    && event.parsedLatitude != nil
                    && event.notificationDate <= fareDate
            },
            sortBy: [SortDescriptor(\.notificationDate, order: .reverse)]
        )
        let starts = try context.fetch(request)

        var result: (latitude: Double, longitude: Double, accuracy: Double?)?
        if let latest = starts.first,
           fareDate.timeIntervalSince(latest.notificationDate) <= maximumJourneyDuration,
           let latitude = latest.parsedLatitude,
           let longitude = latest.parsedLongitude {
            result = (latitude, longitude, latest.parsedLocationAccuracy)
        }
        for start in starts {
            start.clearPaymentDetails()
        }
        return result
    }

    // MARK: - Input limits and privacy

    // Real notification fields are far shorter; this blocks oversized input.
    static let maximumFieldLength = 300

    // Allows for clock differences, but rejects payments dated in the future.
    static let maximumFutureInterval: TimeInterval = 24 * 60 * 60

    // A location is kept only if every value is a real coordinate.
    static func validLocation(
        latitude: Double?,
        longitude: Double?,
        accuracy: Double?
    ) -> (latitude: Double, longitude: Double, accuracy: Double)? {
        guard let latitude, let longitude, let accuracy,
              (-90...90).contains(latitude),
              (-180...180).contains(longitude),
              accuracy.isFinite,
              accuracy >= 0 else {
            return nil
        }
        return (latitude, longitude, accuracy)
    }

    // Older builds stored raw notification text. Clear any that remains.
    static func clearStoredNotificationText(container: ModelContainer) {
        let context = ModelContext(container)
        let request = FetchDescriptor<PaymentImportEvent>(
            predicate: #Predicate { event in
                event.rawTitle != nil || event.rawBody != nil
            }
        )
        guard let events = try? context.fetch(request), !events.isEmpty else {
            return
        }
        for event in events {
            event.rawTitle = nil
            event.rawSubtitle = nil
            event.rawBody = nil
            event.rawTextExpiresAt = nil
        }
        try? context.save()
    }

    // The "octopus-" prefix predates card support. It is kept so existing
    // fingerprints still match and old notifications are not recorded twice.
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
