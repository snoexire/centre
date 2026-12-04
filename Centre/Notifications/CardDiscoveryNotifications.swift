import Foundation
import UserNotifications

enum CardDiscoveryNotifications {
    nonisolated static let sourceIDKey = "cardSourceID"

    static func identifier(for sourceID: String) -> String {
        "card-discovery-\(sourceID)"
    }

    static func requestPermission() async throws -> Bool {
        try await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])
    }

    static func schedule(
        sourceID: String,
        label: String
    ) {
        let content = UNMutableNotificationContent()
        content.title = "New payment label detected"
        content.body =
            "Centre detected “\(label)”. "
            + "Tap to review the detected payment."
        content.sound = .default
        content.userInfo[sourceIDKey] = sourceID

        let request = UNNotificationRequest(
            identifier: identifier(for: sourceID),
            content: content,
            trigger: nil
        )

        let center = UNUserNotificationCenter.current()

        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional
            else {
                return
            }

            // Best effort: the card still appears in Cards to record.
            center.add(request)
        }
    }

    static func clear(sourceID: String) {
        let ids = [identifier(for: sourceID)]
        let center = UNUserNotificationCenter.current()

        center.removePendingNotificationRequests(
            withIdentifiers: ids
        )
        center.removeDeliveredNotifications(
            withIdentifiers: ids
        )
    }
}
