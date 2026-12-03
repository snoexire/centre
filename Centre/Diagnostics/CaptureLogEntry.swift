import Foundation
import CoreLocation

// One local diagnostic record of what Centre received and decided.
// Stored only in the app's own container; never uploaded.
struct CaptureLogEntry: Codable, Identifiable, Equatable {
    enum Kind: String, Codable {
        case payment
        case locationSample
    }

    enum Source: String, Codable, CaseIterable {
        case walletTransaction
        case shortcutInput
        case quickAdd
        case manual
        case testCapture
        case other

        var title: String {
            switch self {
            case .walletTransaction: "Wallet Transaction"
            case .shortcutInput: "Shortcut input"
            case .quickAdd: "Quick-add"
            case .manual: "Manual"
            case .testCapture: "Test capture"
            case .other: "Other"
            }
        }
    }

    enum LocationOrigin: String, Codable {
        // Supplied with the payment input, for example by the Shortcut.
        case payment
        // Requested by Centre from the phone's location services.
        case phone
        case missing

        var title: String {
            switch self {
            case .payment: "From the payment input"
            case .phone: "From the phone (Centre request)"
            case .missing: "Missing"
            }
        }
    }

    enum Outcome: String, Codable {
        case saved
        case savedForReview
        case notificationRequested
        case skipped
        case error

        var title: String {
            switch self {
            case .saved: "Saved"
            case .savedForReview: "Saved for review"
            case .notificationRequested: "Saved for review, notification requested"
            case .skipped: "Skipped"
            case .error: "Error"
            }
        }
    }

    struct Field: Codable, Equatable {
        let name: String
        let value: String
    }

    struct Location: Codable, Equatable {
        let latitude: Double
        let longitude: Double
        // Negative means iOS reported the accuracy as invalid.
        let horizontalAccuracy: Double
        let fixTimestamp: Date
    }

    struct Authorization: Codable, Equatable {
        enum Status: String, Codable {
            case always
            case whileUsing
            case denied
            case restricted
            case notDetermined
            case unknown

            var title: String {
                switch self {
                case .always: "Always"
                case .whileUsing: "While Using"
                case .denied: "Denied"
                case .restricted: "Restricted"
                case .notDetermined: "Not determined"
                case .unknown: "Unknown"
                }
            }
        }

        let status: Status
        let isReducedAccuracy: Bool

        var title: String {
            isReducedAccuracy ? "\(status.title), Reduced Accuracy" : status.title
        }
    }

    var id = UUID()
    let timestamp: Date
    let timeZoneIdentifier: String
    let kind: Kind
    let source: Source
    let rawInput: [Field]
    let location: Location?
    let locationOrigin: LocationOrigin
    // Explains why the location is missing or was not used.
    let locationNote: String?
    let authorization: Authorization
    let placeDecision: CapturePlaceDecision
    let outcome: Outcome
    let outcomeDetail: String

    // Seconds between the fix and this capture. Negative values are kept
    // as-is because they indicate a clock or input problem.
    var locationAge: TimeInterval? {
        location.map { timestamp.timeIntervalSince($0.fixTimestamp) }
    }
}

extension CaptureLogEntry.Authorization {
    init(
        status: CLAuthorizationStatus,
        accuracy: CLAccuracyAuthorization
    ) {
        let mapped: Status = switch status {
        case .authorizedAlways: .always
        case .authorizedWhenInUse: .whileUsing
        case .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notDetermined
        @unknown default: .unknown
        }
        self.init(
            status: mapped,
            isReducedAccuracy: accuracy == .reducedAccuracy
        )
    }

    // Reading these properties does not prompt the user.
    static func current() -> Self {
        let manager = CLLocationManager()
        return Self(
            status: manager.authorizationStatus,
            accuracy: manager.accuracyAuthorization
        )
    }
}

extension CaptureLogEntry.Location {
    init?(_ location: CLLocation?) {
        guard let location else { return nil }
        self.init(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            horizontalAccuracy: location.horizontalAccuracy,
            fixTimestamp: location.timestamp
        )
    }
}

// MARK: - Plain-text export

extension CaptureLogEntry {
    var timeZone: TimeZone {
        TimeZone(identifier: timeZoneIdentifier) ?? .current
    }

    func formattedTimestamp(_ date: Date) -> String {
        var style = Date.ISO8601FormatStyle(timeZone: timeZone)
        style = style.year().month().day().time(includingFractionalSeconds: false).timeZone(separator: .colon)
        return date.formatted(style)
    }

    // Everything shown on screen, unmasked, for pasting into a bug report.
    var plainText: String {
        var lines: [String] = []
        lines.append("Centre Capture Log entry \(id.uuidString)")
        lines.append("Timestamp: \(formattedTimestamp(timestamp)) (\(timeZoneIdentifier))")
        lines.append("Kind: \(kind == .payment ? "Payment event" : "Location sample / place decision")")
        lines.append("Source: \(source.title)")

        lines.append("")
        lines.append("Raw input:")
        if rawInput.isEmpty {
            lines.append("  (none)")
        }
        for field in rawInput {
            lines.append("  \(field.name): \(field.value)")
        }

        lines.append("")
        lines.append("Location:")
        lines.append("  Origin: \(locationOrigin.title)")
        if let location {
            lines.append(String(format: "  Latitude: %.6f", location.latitude))
            lines.append(String(format: "  Longitude: %.6f", location.longitude))
            lines.append(String(format: "  Horizontal accuracy: %.1f m", location.horizontalAccuracy))
            lines.append("  Fix taken: \(formattedTimestamp(location.fixTimestamp))")
            if let locationAge {
                lines.append(String(format: "  Fix age at capture: %.1f s", locationAge))
            }
        }
        if let locationNote {
            lines.append("  Note: \(locationNote)")
        }
        lines.append("  Centre location permission: \(authorization.title)")

        lines.append("")
        lines.append("Place matching:")
        lines.append("  Reason: \(placeDecision.reason.title)")
        lines.append("  Chosen: \(placeDecision.chosenSummary)")
        if let detail = placeDecision.detail {
            lines.append("  Detail: \(detail)")
        }
        if placeDecision.candidates.isEmpty {
            lines.append("  Candidates: none within \(Int(CapturePlaceDecision.nearbyDistance)) m")
        } else {
            lines.append("  Candidates (within \(Int(CapturePlaceDecision.nearbyDistance)) m):")
            for candidate in placeDecision.candidates {
                lines.append(
                    String(
                        format: "    %@ [%@] distance %.1f m, radius %.0f m%@",
                        candidate.name,
                        candidate.placeID,
                        candidate.distance,
                        candidate.radius,
                        candidate.isWithinRadius ? ", within radius + accuracy" : ""
                    )
                )
            }
        }

        lines.append("")
        lines.append("Result: \(outcome.title)")
        lines.append("  \(outcomeDetail)")
        return lines.joined(separator: "\n")
    }
}
