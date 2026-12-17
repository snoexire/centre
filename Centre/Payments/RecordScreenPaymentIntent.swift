import AppIntents
import CoreLocation
import Foundation

struct RecordScreenPaymentIntent: AppIntent {
    static var title: LocalizedStringResource = "Record Payment from Screen"
    static var description = IntentDescription(
        "Records a payment from the text of a payment app's success screen (AlipayHK, WeChat Pay, PayMe, bank apps)."
    )
    static var openAppWhenRun = false

    @Parameter(title: "Screen Text")
    var screenText: String

    @Parameter(title: "Location", description: "Optional. Use Current Location to name the shop when the screen shows a payment within two minutes of now.")
    var location: CLPlacemark?

    @MainActor
    func perform() async throws -> some IntentResult {
        let fix = location?.location
        let message: String
        do {
            message = try PaymentImportService.recordScreen(
                screenText: screenText,
                latitude: fix?.coordinate.latitude,
                longitude: fix?.coordinate.longitude,
                accuracy: fix?.horizontalAccuracy,
                logCapture: Self.logCapture
            )
        } catch {
            ShortcutReceiptStatus.recordReceipt(result: "Screen payment import failed.")
            throw error
        }
        ShortcutReceiptStatus.recordReceipt(result: message)
        // A tap on a screen that isn't a finished payment (an accidental
        // Back Tap) does nothing: no error, no notification.
        return .result()
    }

    // The Wallet log builder includes the original input. Screen captures
    // use a separate entry containing only the parsed payment.
    @MainActor
    private static func logCapture(_ payment: WalletNotificationRouter.Payment?, message: String) {
        guard CaptureLogFeature.isEnabled else { return }
        let fields: [CaptureLogEntry.Field]
        if let payment {
            fields = [
                .init(name: "App", value: payment.paymentMethod),
                .init(name: "Amount", value: "HKD \(CaptureLogRecorder.minorUnits(payment.amountInCents))"),
                .init(name: "Merchant", value: payment.merchant)
            ]
        } else {
            fields = [.init(name: "Parsed payment", value: "no payment found")]
        }
        CaptureLogRecorder.log(CaptureLogEntry(
            timestamp: .now,
            timeZoneIdentifier: TimeZone.current.identifier,
            kind: .payment,
            source: .shortcutInput,
            rawInput: fields,
            location: nil,
            locationOrigin: .missing,
            locationNote: nil,
            authorization: .current(),
            placeDecision: CapturePlaceDecision.decide(merchant: nil, location: nil),
            outcome: CaptureLogRecorder.outcome(forImportMessage: message, notificationRequested: false),
            outcomeDetail: message
        ))
    }
}
