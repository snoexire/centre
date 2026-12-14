import Foundation
import CoreLocation

// The one rule for "is this payment near a place?". ExpenseDetailView,
// LearnedPlaces and the Capture Log all use it.
enum CentrePlaceMatcher {
    struct Match: Identifiable {
        let place: CentrePlace
        let distance: CLLocationDistance

        var id: String {
            place.id
        }
    }

    // Locations vaguer than this are never matched to a place.
    static let maximumAccuracy: CLLocationAccuracy = 100

    static func isUsable(accuracy: Double) -> Bool {
        accuracy.isFinite && accuracy >= 0 && accuracy <= maximumAccuracy
    }

    // A saved location that is accurate enough to match, or nil.
    static func usableLocation(
        latitude: Double?,
        longitude: Double?,
        accuracy: Double?
    ) -> CLLocation? {
        guard let latitude,
              let longitude,
              let accuracy,
              latitude.isFinite,
              longitude.isFinite,
              (-90.0...90.0).contains(latitude),
              (-180.0...180.0).contains(longitude),
              isUsable(accuracy: accuracy) else {
            return nil
        }
        return CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            altitude: 0,
            horizontalAccuracy: accuracy,
            verticalAccuracy: -1,
            timestamp: Date()
        )
    }

    // A place matches within its radius plus the location's accuracy.
    static func isMatch(
        distance: CLLocationDistance,
        radius: CLLocationDistance,
        accuracy: Double
    ) -> Bool {
        distance <= radius + accuracy
    }

    static func matches(
        latitude: Double?,
        longitude: Double?,
        accuracy: Double?
    ) -> [Match] {
        guard let location = usableLocation(
            latitude: latitude,
            longitude: longitude,
            accuracy: accuracy
        ) else {
            return []
        }

        return CentrePlaceCatalog.places.compactMap { place in
            let distance = location.distance(
                from: CLLocation(latitude: place.latitude, longitude: place.longitude)
            )
            guard isMatch(
                distance: distance,
                radius: place.matchingRadius,
                accuracy: location.horizontalAccuracy
            ) else {
                return nil
            }
            return Match(place: place, distance: distance)
        }
        .sorted { first, second in
            if first.distance == second.distance {
                return first.place.id < second.place.id
            }

            return first.distance < second.distance
        }
    }
}
