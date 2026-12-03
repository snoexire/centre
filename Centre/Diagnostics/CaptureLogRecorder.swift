import Foundation
import CoreLocation

// Builds capture log entries from values Centre already receives.
// Builders are pure so tests can check them without a device.
@MainActor
enum CaptureLogRecorder {
    // Set by PaymentImportService when it hands a card discovery alert to iOS
    // during the current import. Reset before each import.
    static var discoveryNotificationRequested = false

    // MARK: Payment input (App Intent / Shortcut)

    static func paymentEntry(
        title: String,
        subtitle: String,
        body: String,
        notificationDate: Date,
        source: CaptureLogEntry.Source,
        suppliedLocation: CLLocation?,
        importMessage: String?,
        importError: (any Error)?,
        notificationRequested: Bool,
        authorization: CaptureLogEntry.Authorization,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> CaptureLogEntry {
        var fields = [
            CaptureLogEntry.Field(name: "Notification title (card label)", value: title),
            CaptureLogEntry.Field(name: "Notification subtitle", value: subtitle),
            CaptureLogEntry.Field(name: "Notification body", value: body),
            CaptureLogEntry.Field(
                name: "Notification date",
                value: notificationDate.formatted(.iso8601)
            )
        ]

        let parsed = parsePayment(title: title, subtitle: subtitle, body: body, date: notificationDate)
        if let parsed {
            fields.append(.init(name: "Parsed merchant", value: parsed.merchant))
            fields.append(.init(
                name: "Parsed amount",
                value: "\(parsed.currencyCode) \(minorUnits(parsed.amountInCents))"
            ))
            fields.append(.init(name: "Parsed payment method", value: parsed.paymentMethod))
            fields.append(.init(name: "Parser", value: parsed.parserID))
        } else {
            fields.append(.init(name: "Parsed payment", value: "Not a supported payment format"))
        }

        let location = CaptureLogEntry.Location(suppliedLocation)

        let outcome: CaptureLogEntry.Outcome
        let detail: String
        if let importError {
            outcome = .error
            detail = "Import failed: \(importError.localizedDescription)"
        } else {
            let message = importMessage ?? ""
            outcome = Self.outcome(forImportMessage: message, notificationRequested: notificationRequested)
            detail = message
        }

        return CaptureLogEntry(
            timestamp: now,
            timeZoneIdentifier: timeZone.identifier,
            kind: .payment,
            source: source,
            rawInput: fields,
            location: location,
            locationOrigin: location == nil ? .missing : .payment,
            locationNote: location == nil
                ? "The payment input had no location. Centre does not request phone location for imported payments."
                : nil,
            authorization: authorization,
            placeDecision: CapturePlaceDecision.decide(merchant: parsed?.merchant, location: location),
            outcome: outcome,
            outcomeDetail: detail
        )
    }

    // Maps PaymentImportService's user-facing result to a log outcome.
    static func outcome(
        forImportMessage message: String,
        notificationRequested: Bool
    ) -> CaptureLogEntry.Outcome {
        if message.hasPrefix("Payment saved in Centre") {
            return .saved
        }
        if message.contains("saved for review") {
            return notificationRequested ? .notificationRequested : .savedForReview
        }
        return .skipped
    }

    private static func parsePayment(
        title: String,
        subtitle: String,
        body: String,
        date: Date
    ) -> WalletNotificationRouter.Payment? {
        if case .payment(let payment) = WalletNotificationRouter.parse(
            title: title,
            subtitle: subtitle,
            body: body,
            date: date
        ) {
            return payment
        }
        return CardNotificationParser.parse(
            title: title,
            subtitle: subtitle,
            body: body,
            date: date,
            paymentMethod: "Other"
        )
    }

    // MARK: Location sample without a payment

    static func locationSampleEntry(
        source: CaptureLogEntry.Source,
        context: String,
        location: CLLocation?,
        locationStatus: String,
        outcomeDetail: String,
        authorization: CaptureLogEntry.Authorization,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> CaptureLogEntry {
        let captured = CaptureLogEntry.Location(location)
        return CaptureLogEntry(
            timestamp: now,
            timeZoneIdentifier: timeZone.identifier,
            kind: .locationSample,
            source: source,
            rawInput: [.init(name: "Trigger", value: context)],
            location: captured,
            locationOrigin: captured == nil ? .missing : .phone,
            locationNote: locationStatus,
            authorization: authorization,
            placeDecision: CapturePlaceDecision.decide(merchant: nil, location: captured),
            outcome: .skipped,
            outcomeDetail: outcomeDetail
        )
    }

    // MARK: Manual expense

    static func manualEntry(
        amountInCents: Int,
        merchant: String,
        category: String,
        paymentMethod: String,
        date: Date,
        venue: CentrePlace?,
        placeText: String?,
        saveError: (any Error)?,
        authorization: CaptureLogEntry.Authorization,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> CaptureLogEntry {
        var fields = [
            CaptureLogEntry.Field(name: "Amount", value: "HKD \(minorUnits(amountInCents))"),
            CaptureLogEntry.Field(name: "Paid to", value: merchant),
            CaptureLogEntry.Field(name: "Category", value: category),
            CaptureLogEntry.Field(name: "Payment method", value: paymentMethod),
            CaptureLogEntry.Field(name: "Date", value: date.formatted(.iso8601))
        ]
        if let placeText {
            fields.append(.init(name: "Place", value: placeText))
        }

        return CaptureLogEntry(
            timestamp: now,
            timeZoneIdentifier: timeZone.identifier,
            kind: .payment,
            source: .manual,
            rawInput: fields,
            location: nil,
            locationOrigin: .missing,
            locationNote: "Manual expenses are saved without coordinates.",
            authorization: authorization,
            placeDecision: .userSelected(venue: venue, placeText: placeText),
            outcome: saveError == nil ? .saved : .error,
            outcomeDetail: saveError.map { "Save failed: \($0.localizedDescription)" }
                ?? "Manual expense saved."
        )
    }

    // Plain "12.30" so the copied text has no locale-specific symbols.
    static func minorUnits(_ cents: Int) -> String {
        let sign = cents < 0 ? "-" : ""
        let value = abs(cents)
        return String(format: "%@%d.%02d", sign, value / 100, value % 100)
    }

    // MARK: Store helpers

    static func log(_ entry: CaptureLogEntry) {
        CaptureLogStore.shared.append(entry)
    }
}
