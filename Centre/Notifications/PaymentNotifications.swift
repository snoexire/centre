import CoreLocation
import Foundation
import UserNotifications

// The notification after each recorded payment: "Recorded HK$42.00" and
// where it was. Tapping it opens the transaction, where people say what it
// was (Canteen, Café, Vending machine…). MTR fares need no answer, so theirs
// is quiet (no sound or banner, straight to Notification Centre) and names
// the stations: "MTR · HK$9.20, University → Central".
enum PaymentNotifications {
    nonisolated static let expenseIDKey = "expenseID"

    struct Payment {
        let id: String
        let amountInCents: Int
        let merchant: String
        let latitude: Double?
        let longitude: Double?
        let accuracy: Double?
        // Paid in another currency: what to show instead of HK$ ("¥1,200").
        var originalText: String? = nil
        var isMTR = false
        var journeyStartLatitude: Double? = nil
        var journeyStartLongitude: Double? = nil
        // Shown after the amount when the payment isn't from today ("12 Nov").
        var dateText: String? = nil
    }

    // The notification being prepared. The Shortcut's action waits for it,
    // so iOS doesn't stop Centre while station names are looked up.
    static var inFlight: Task<Void, Never>?

    static func schedule(_ payment: Payment) {
        guard payment.isMTR else {
            let content = UNMutableNotificationContent()
            content.title = "Recorded \(payment.originalText ?? Centre.hkd(payment.amountInCents))"
                + (payment.dateText.map { " \u{00B7} \($0)" } ?? "")
            content.body = body(for: payment) + " Tap for more details."
            content.sound = .default
            post(content, for: payment)
            return
        }
        inFlight = Task {
            async let start = station(payment.journeyStartLatitude, payment.journeyStartLongitude)
            async let end = station(payment.latitude, payment.longitude)
            let (from, to) = await (start, end)
            let content = UNMutableNotificationContent()
            content.title = "MTR · \(Centre.hkd(payment.amountInCents))"
            content.body = journey(from: from, to: to)
            content.interruptionLevel = .passive
            post(content, for: payment)
        }
    }

    // "University → Central", "To Central", or "Fare recorded".
    static func journey(from: String?, to: String?) -> String {
        switch (from, to) {
        case let (from?, to?) where from != to: "\(from) → \(to)"
        case let (_, to?): "To \(to)"
        case let (from?, nil): "From \(from)"
        default: "Fare recorded"
        }
    }

    // The nearest station, or nil after a few seconds (no signal underground).
    private static func station(_ latitude: Double?, _ longitude: Double?) async -> String? {
        guard let latitude, let longitude else { return nil }
        let location = CLLocation(latitude: latitude, longitude: longitude)
        return await withTaskGroup(of: String?.self) { group in
            group.addTask { await AreaLookup.stationOrArea(near: location) }
            group.addTask {
                try? await Task.sleep(for: .seconds(4))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private static func post(_ content: UNMutableNotificationContent, for payment: Payment) {
        content.threadIdentifier = "payments"
        content.userInfo[expenseIDKey] = payment.id

        let request = UNNotificationRequest(
            identifier: "payment-\(payment.id)",
            content: content,
            trigger: nil
        )
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional else { return }
            center.add(request)
        }
    }

    // "You made a purchase at Morningside Canteen." when the place is
    // known, "Looks like you made a purchase at New Asia College." when
    // it's a guess from where the phone was, otherwise the shop's name.
    static func body(for payment: Payment) -> String {
        let merchant = payment.merchant
        if ExpensePlaceAnnotation.place(in: merchant) != nil {
            return "You made a purchase at \(ExpensePlaceAnnotation.displayText(in: merchant))."
        }
        if let group = CampusMerchantAliases.group(for: merchant) ?? nearestGroup(payment) {
            return "Looks like you made a purchase at \(group.name)."
        }
        let name = ExpensePlaceAnnotation.merchant(in: merchant)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if ExpensePlaceAnnotation.isUnnamed(name) {
            return "You made a purchase."
        }
        return "You made a purchase at \(name)."
    }

    private static func nearestGroup(_ payment: Payment) -> CentrePlaceGroup? {
        CentrePlaceMatcher.matches(
            latitude: payment.latitude,
            longitude: payment.longitude,
            accuracy: payment.accuracy
        ).first?.place.group
    }
}
