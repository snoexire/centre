import Foundation
import SwiftData

@MainActor
enum PaymentImportService {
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
        var savedCard: CentreExpense?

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
            let topUp = parsedCardPayment.flatMap { TopUpMerchants.classification(for: $0.merchant) }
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
                      topUp == nil,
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
                var known = topUp ?? parsedCardPayment.flatMap {
                    CampusMerchantAliases.autoClassification(for: $0.merchant)
                }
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
                // Top-ups and online payments have no physical shop.
                if topUp == nil, let latitude, let longitude,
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
                if parsedCardPayment != nil, topUp == nil { savedCard = expense }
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
        if let savedCard { BrandSpots.learn(from: savedCard) }
        if saved?.latitude != nil { PlaceFill.afterImport(in: context) }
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
    
    static func retainLatestWaitingPayment(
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
            // Keep a shop's location for approval, even when the card is new.
            // Top-ups and online payments need no coordinates while waiting.
            if let latitude, let longitude,
               !TopUpMerchants.isTopUp(merchant: payment.merchant),
               !CampusMerchantAliases.isOnline(merchant: payment.merchant) {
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
}
