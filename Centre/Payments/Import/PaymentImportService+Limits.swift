import Foundation
import SwiftData
import CryptoKit

extension PaymentImportService {
    // MARK: - MTR journeys

    // A fare is charged at the exit gate, at most a few hours after entry.
    static let maximumJourneyDuration: TimeInterval = 3 * 60 * 60

    // The entry location for an MTR fare: the latest "Trip in Progress"
    // with a location before the fare. Every saved entry location up to
    // the fare is then cleared, so none is kept longer than needed.
    static func takeJourneyStart(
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
    static func makeFingerprint(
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
