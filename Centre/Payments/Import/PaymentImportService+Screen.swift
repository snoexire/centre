import Foundation
import SwiftData
import CryptoKit

// Payments read from an app's "successful" screen with Back Tap
// (AlipayHK, WeChat Pay, PayMe, bank apps). See ScreenPaymentParser.
extension PaymentImportService {
    static let screenTooLong = "Screen text is too long. No expense recorded."
    static let noScreenPayment = "No payment found on that screen"
    static let screenAlreadyRecorded = "This payment was already recorded."

    static let maximumScreenTextLength = 4_000
    static let maximumScreenLines = 200
    // The success screen and the same payment opened from history are
    // one payment when they're this close together.
    static let screenDuplicateWindow: TimeInterval = 10 * 60

    static func recordScreen(
        screenText: String,
        latitude: Double? = nil,
        longitude: Double? = nil,
        accuracy: Double? = nil,
        logCapture: ((WalletNotificationRouter.Payment?, String) -> Void)? = nil
    ) throws -> String {
        try recordScreen(
            screenText: screenText,
            latitude: latitude,
            longitude: longitude,
            accuracy: accuracy,
            context: ModelContext(CentreDataStore.container),
            logCapture: logCapture
        )
    }

    static func recordScreen(
        screenText: String,
        latitude: Double? = nil,
        longitude: Double? = nil,
        accuracy: Double? = nil,
        now: Date = .now,
        context: ModelContext,
        logCapture: ((WalletNotificationRouter.Payment?, String) -> Void)? = nil
    ) throws -> String {
        // Any Shortcut can call the intent, so the text is untrusted.
        guard screenText.count <= maximumScreenTextLength,
              screenText.count(where: \.isNewline) < maximumScreenLines else {
            logCapture?(nil, screenTooLong)
            return screenTooLong
        }
        guard let result = ScreenPaymentParser.read(screenText, now: now) else {
            logCapture?(nil, noScreenPayment)
            return noScreenPayment
        }
        let payment = result.payment
        context.autosaveEnabled = false

        let fingerprint = try screenFingerprint(result)
        var eventRequest = FetchDescriptor<PaymentImportEvent>(
            predicate: #Predicate { $0.fingerprint == fingerprint }
        )
        eventRequest.fetchLimit = 1
        if try context.fetch(eventRequest).first != nil
            || isAlreadyRecorded(payment, context: context) {
            logCapture?(payment, screenAlreadyRecorded)
            return screenAlreadyRecorded
        }

        // Paid to one of your own accounts before: a top-up, not spending.
        let category = TopUpPayees.contains(payment.merchant)
            ? TopUpMerchants.category
            : payment.category
        let expense = CentreExpense(
            amountInCents: payment.amountInCents,
            merchant: payment.merchant,
            category: category,
            paymentMethod: payment.paymentMethod,
            date: payment.date
        )
        // A history screen can be opened anywhere. Trust the supplied fix
        // only when the payment itself has a recent timestamp on screen.
        if result.dateFromScreen, abs(now.timeIntervalSince(payment.date)) <= 120,
           category != TopUpMerchants.category,
           !CampusMerchantAliases.isOnline(merchant: payment.merchant),
           let fix = validLocation(latitude: latitude, longitude: longitude, accuracy: accuracy) {
            expense.latitude = fix.latitude
            expense.longitude = fix.longitude
            expense.locationAccuracy = fix.accuracy
            expense.locationCapturedAt = now
        }
        context.insert(expense)

        let event = PaymentImportEvent(
            fingerprint: fingerprint,
            notificationDate: payment.date,
            source: "back-tap"
        )
        event.status = "recorded"
        event.parserID = payment.parserID
        event.linkedExpenseID = expense.notificationID
        event.processingNote = "Expense saved from screen."
        context.insert(event)

        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }

        if expense.latitude != nil { PlaceFill.afterImport(in: context) }
        if notifiesPayments {
            PaymentNotifications.schedule(PaymentNotifications.Payment(
                id: expense.notificationID,
                amountInCents: expense.amountInCents,
                merchant: expense.merchant,
                latitude: expense.latitude,
                longitude: expense.longitude,
                accuracy: expense.locationAccuracy,
                // An older payment opened from history says which day it
                // was filed under, so it isn't hunted for in this month.
                dateText: Calendar.current.isDateInToday(expense.date)
                    ? nil
                    : expense.date.formatted(.dateTime.day().month(.abbreviated))
            ))
        }
        let message = "Payment saved in Centre."
        logCapture?(payment, message)
        return message
    }

    // The transaction number when the screen shows one; otherwise the
    // payment's details to the minute.
    private static func screenFingerprint(_ result: ScreenPaymentParser.Result) throws -> String {
        let payment = result.payment
        let fields = result.reference.map { [payment.paymentMethod, $0] } ?? [
            payment.paymentMethod,
            String(payment.amountInCents),
            payment.merchant.lowercased(),
            String(Int(payment.date.timeIntervalSince1970 / 60))
        ]
        let digest = SHA256.hash(data: try JSONEncoder().encode(fields))
        return "screen-" + digest.map { String(format: "%02x", $0) }.joined()
    }

    // Double-tapping the success screen and then the same payment in the
    // app's history records it once: same amount and app, same person or
    // shop (or none named), within a few minutes. Only screen payments count,
    // so a card payment of the same amount is never mistaken for one.
    private static func isAlreadyRecorded(
        _ payment: WalletNotificationRouter.Payment,
        context: ModelContext
    ) throws -> Bool {
        let amount = payment.amountInCents
        let method = payment.paymentMethod
        let start = payment.date.addingTimeInterval(-screenDuplicateWindow)
        let end = payment.date.addingTimeInterval(screenDuplicateWindow)
        let request = FetchDescriptor<CentreExpense>(
            predicate: #Predicate { expense in
                expense.amountInCents == amount
                    && expense.date >= start
                    && expense.date <= end
            }
        )
        let generic: Set<String> = ["alipayhk", "wechat pay", "payme", "fps transfer", "bank transfer", "payment"]
        let name = payment.merchant.lowercased()
        let candidates = try context.fetch(request)
        guard !candidates.isEmpty else { return false }
        let parserID = ScreenPaymentParser.parserID
        let screenEvents = try context.fetch(FetchDescriptor<PaymentImportEvent>(
            predicate: #Predicate { $0.parserID == parserID && $0.linkedExpenseID != nil }
        ))
        let fromScreens = Set(screenEvents.compactMap(\.linkedExpenseID))
        return candidates.contains { expense in
            guard fromScreens.contains(expense.notificationID) else { return false }
            // "Other" means the app wasn't recognised on one of the screens.
            guard expense.paymentMethod == method || expense.paymentMethod == "Other" || method == "Other" else {
                return false
            }
            let other = ExpensePlaceAnnotation.merchant(in: expense.merchant).lowercased()
            return other == name || generic.contains(other) || generic.contains(name)
        }
    }
}
