import CoreLocation
import Foundation
import MapKit

enum NearbyBusinessLookup {
    static func nearestName(near location: CLLocation) async -> String? {
        let radius: CLLocationDistance = 100
        let request = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: radius)
        request.pointOfInterestFilter = MKPointOfInterestFilter(excluding: [
            .publicTransport, .parking, .atm, .evCharger, .park, .school,
            .university, .hospital, .police, .postOffice, .restroom, .fireStation,
            .mailbox, .library, .landmark, .nationalPark, .beach, .informationBooth
        ])
        guard let response = try? await MKLocalSearch(request: request).start() else {
            return nil
        }
        // Maps can also return uncategorized buildings and street addresses.
        let candidates = response.mapItems.compactMap { item -> (name: String?, distance: Double)? in
            guard item.pointOfInterestCategory != nil else { return nil }
            let distance = item.location.distance(from: location)
            guard distance <= radius else { return nil }
            return (item.name, distance)
        }
        return nearest(candidates)
    }

    nonisolated static func nearest(_ candidates: [(name: String?, distance: Double)]) -> String? {
        candidates.compactMap { candidate -> (name: String, distance: Double)? in
            guard let name = candidate.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { return nil }
            return (name, candidate.distance)
        }.min { $0.distance < $1.distance }?.name
    }
}
