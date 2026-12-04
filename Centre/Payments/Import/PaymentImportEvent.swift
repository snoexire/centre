import Foundation
import SwiftData

// One received payment notification. Kept so the same notification is never
// recorded twice, and to hold a card payment while its label awaits approval.
@Model
final class PaymentImportEvent {
    var id: String = UUID().uuidString

    // SHA-256 of the notification fields, used for duplicate detection.
    var fingerprint: String = ""
    var notificationDate: Date = Date()
    var receivedAt: Date = Date()

    // Where the input came from, for example "unknown" or "admin-simulator".
    var source: String = "unknown"

    // pending, awaitingSourceApproval, superseded,
    // recorded, ignored, needsReview, failed
    var status: String = "pending"

    var parserID: String?
    var linkedExpenseID: String?
    var processingNote: String?

    // No longer written. Older builds stored the raw notification text here;
    // CentreApp clears it at launch. Kept only so the store schema is unchanged.
    var rawTitle: String?
    var rawSubtitle: String?
    var rawBody: String?
    var rawTextExpiresAt: Date?

    // The parsed payment, kept only while it waits for card approval.
    var paymentSourceNormalizedLabel: String?
    var parsedAmountInCents: Int?
    var parsedCurrencyCode: String?
    var parsedMerchant: String?
    var parsedCategory: String?
    var parsedPaymentMethod: String?
    var parsedLatitude: Double?
    var parsedLongitude: Double?
    var parsedLocationAccuracy: Double?
    var parsedLocationCapturedAt: Date?

    init(
        fingerprint: String,
        notificationDate: Date,
        source: String
    ) {
        self.fingerprint = fingerprint
        self.notificationDate = notificationDate
        self.source = source
    }

    // Removes the payment details and location once they are no longer needed.
    func clearPaymentDetails() {
        parsedAmountInCents = nil
        parsedCurrencyCode = nil
        parsedMerchant = nil
        parsedCategory = nil
        parsedPaymentMethod = nil
        parsedLatitude = nil
        parsedLongitude = nil
        parsedLocationAccuracy = nil
        parsedLocationCapturedAt = nil
        rawTitle = nil
        rawSubtitle = nil
        rawBody = nil
        rawTextExpiresAt = nil
    }
}
