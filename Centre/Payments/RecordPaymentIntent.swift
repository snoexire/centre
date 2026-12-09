import AppIntents
import CoreLocation
import Foundation

struct RecordOctopusNotificationIntent: AppIntent {
    static var title: LocalizedStringResource =
        "Record Payment in Centre"

    static var description = IntentDescription(
        "Records supported Wallet payment notifications in Centre."
    )

    static var openAppWhenRun: Bool = false

    @Parameter(title: "Notification Title")
    var notificationTitle: String

    @Parameter(title: "Notification Subtitle")
    var notificationSubtitle: String

    @Parameter(title: "Notification Body")
    var notificationBody: String

    @Parameter(title: "Notification Date")
    var notificationDate: Date

    @Parameter(title: "Location")
    var location: CLPlacemark?

    // Optional, so existing Shortcuts keep working. A Shortcut copy can set
    // this to label entries in the beta Capture Log.
    @Parameter(title: "Capture Source")
    var captureSource: CaptureSourceOption?

    // Returns no text: Shortcuts would show it as its own banner (in the
    // Dynamic Island). Centre sends its own notification instead
    // (PaymentNotifications), which opens the payment when tapped.
    @MainActor
    func perform() async throws -> some IntentResult {
        let lat = location?.location?.coordinate.latitude
        let lon = location?.location?.coordinate.longitude
        let accuracy = location?.location?.horizontalAccuracy

        CaptureLogRecorder.discoveryNotificationRequested = false
        let message: String
        do {
            message = try PaymentImportService.record(
                title: notificationTitle,
                subtitle: notificationSubtitle,
                body: notificationBody,
                date: notificationDate,
                source: "unknown",
                latitude: lat,
                longitude: lon,
                accuracy: accuracy
            )
        } catch {
            ShortcutReceiptStatus.recordReceipt(
                result: "Import failed: \(error.localizedDescription)"
            )
            logCapture(message: nil, error: error)
            throw error
        }
        ShortcutReceiptStatus.recordReceipt(result: message)
        logCapture(message: message, error: nil)
        // An MTR notification looks up station names first.
        await PaymentNotifications.inFlight?.value

        return .result()
    }

    @MainActor
    private func logCapture(message: String?, error: (any Error)?) {
        guard CaptureLogFeature.isEnabled else { return }
        CaptureLogRecorder.log(
            CaptureLogRecorder.paymentEntry(
                title: notificationTitle,
                subtitle: notificationSubtitle,
                body: notificationBody,
                notificationDate: notificationDate,
                source: captureSource?.logSource ?? .shortcutInput,
                suppliedLocation: location?.location,
                importMessage: message,
                importError: error,
                notificationRequested: CaptureLogRecorder.discoveryNotificationRequested,
                authorization: .current()
            )
        )
    }
}

enum CaptureSourceOption: String, AppEnum {
    case walletTransaction
    case shortcutInput

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Capture Source"

    static var caseDisplayRepresentations: [CaptureSourceOption: DisplayRepresentation] = [
        .walletTransaction: "Wallet Transaction",
        .shortcutInput: "Shortcut input"
    ]

    var logSource: CaptureLogEntry.Source {
        switch self {
        case .walletTransaction: .walletTransaction
        case .shortcutInput: .shortcutInput
        }
    }
}
