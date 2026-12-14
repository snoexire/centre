import Foundation
import CoreLocation

// What Centre would suggest for a capture, using the same bundled catalog,
// matcher and merchant aliases as the transaction screens. Centre does not
// store a chosen place on expenses; this records the suggestion at capture time.
struct CapturePlaceDecision: Codable, Equatable {
    enum Reason: String, Codable {
        case merchantAlias
        case closestWithinRadius
        case noMatch
        case accuracyTooBroad
        case locationMissing
        case userSelected
        case notApplicable

        var title: String {
            switch self {
            case .merchantAlias: "Merchant alias"
            case .closestWithinRadius: "Closest within radius"
            case .noMatch: "No match"
            case .accuracyTooBroad: "Accuracy too broad (over 100 m)"
            case .locationMissing: "Location missing"
            case .userSelected: "Chosen by user"
            case .notApplicable: "Not applicable"
            }
        }
    }

    struct Candidate: Codable, Equatable {
        let placeID: String
        let name: String
        let group: String
        let latitude: Double
        let longitude: Double
        let distance: CLLocationDistance
        let radius: CLLocationDistance
        // True when the matcher would offer it: distance <= radius + accuracy.
        let isWithinRadius: Bool
    }

    // Places closer than this are listed as candidates for context, even
    // when they are outside their matching radius.
    static let nearbyDistance: CLLocationDistance = 300

    let candidates: [Candidate]
    let chosenPlaceID: String?
    let chosenPlaceName: String?
    let aliasGroup: String?
    let reason: Reason
    let detail: String?

    var chosenSummary: String {
        if let chosenPlaceName, let chosenPlaceID {
            return "\(chosenPlaceName) [\(chosenPlaceID)]"
        }
        if let chosenPlaceName {
            return chosenPlaceName
        }
        if let aliasGroup {
            return "No venue (alias suggests \(aliasGroup))"
        }
        return "None"
    }

    @MainActor
    static func decide(
        merchant: String?,
        location: CaptureLogEntry.Location?,
        catalog: [CentrePlace]? = nil
    ) -> CapturePlaceDecision {
        let catalog = catalog ?? CentrePlaceCatalog.places
        let aliasGroup = merchant.flatMap(CampusMerchantAliases.group(for:))

        guard let location else {
            return CapturePlaceDecision(
                candidates: [],
                chosenPlaceID: nil,
                chosenPlaceName: nil,
                aliasGroup: aliasGroup?.rawValue,
                reason: aliasGroup == nil ? .locationMissing : .merchantAlias,
                detail: aliasGroup.map {
                    "Merchant alias suggests \($0.rawValue); no location to confirm a venue."
                }
            )
        }

        let point = CLLocation(latitude: location.latitude, longitude: location.longitude)
        let accuracy = location.horizontalAccuracy
        let usableAccuracy = CentrePlaceMatcher.isUsable(accuracy: accuracy)

        let candidates = catalog.compactMap { place -> Candidate? in
            let distance = point.distance(
                from: CLLocation(latitude: place.latitude, longitude: place.longitude)
            )
            let isWithinRadius = usableAccuracy && CentrePlaceMatcher.isMatch(
                distance: distance, radius: place.matchingRadius, accuracy: accuracy
            )
            guard distance <= nearbyDistance || isWithinRadius else { return nil }
            return Candidate(
                placeID: place.id,
                name: place.name,
                group: place.group.rawValue,
                latitude: place.latitude,
                longitude: place.longitude,
                distance: distance,
                radius: place.matchingRadius,
                isWithinRadius: isWithinRadius
            )
        }
        .sorted { ($0.distance, $0.placeID) < ($1.distance, $1.placeID) }

        guard usableAccuracy else {
            return CapturePlaceDecision(
                candidates: candidates,
                chosenPlaceID: nil,
                chosenPlaceName: nil,
                aliasGroup: aliasGroup?.rawValue,
                reason: .accuracyTooBroad,
                detail: String(
                    format: "Reported accuracy %.0f m is outside the matcher's 0–100 m range.",
                    accuracy
                )
            )
        }

        // CentrePlaceMatcher's rule and ordering.
        let matches = candidates.filter(\.isWithinRadius)

        if let aliasGroup,
           let aliasMatch = matches.first(where: { $0.group == aliasGroup.rawValue }) {
            return CapturePlaceDecision(
                candidates: candidates,
                chosenPlaceID: aliasMatch.placeID,
                chosenPlaceName: aliasMatch.name,
                aliasGroup: aliasGroup.rawValue,
                reason: .merchantAlias,
                detail: "Merchant alias \(aliasGroup.rawValue) confirmed by a nearby venue."
            )
        }

        if let closest = matches.first {
            return CapturePlaceDecision(
                candidates: candidates,
                chosenPlaceID: closest.placeID,
                chosenPlaceName: closest.name,
                aliasGroup: aliasGroup?.rawValue,
                reason: .closestWithinRadius,
                detail: aliasGroup.map {
                    "Merchant alias suggests \($0.rawValue), but no \($0.rawValue) venue is within radius."
                }
            )
        }

        return CapturePlaceDecision(
            candidates: candidates,
            chosenPlaceID: nil,
            chosenPlaceName: nil,
            aliasGroup: aliasGroup?.rawValue,
            reason: .noMatch,
            detail: aliasGroup.map {
                "Merchant alias suggests \($0.rawValue), but no venue is within radius."
            }
        )
    }

    @MainActor
    static func userSelected(venue: CentrePlace?, placeText: String?) -> CapturePlaceDecision {
        CapturePlaceDecision(
            candidates: [],
            chosenPlaceID: venue?.id,
            chosenPlaceName: venue?.name ?? placeText,
            aliasGroup: nil,
            reason: placeText == nil ? .notApplicable : .userSelected,
            detail: placeText == nil ? "No place entered." : nil
        )
    }
}
