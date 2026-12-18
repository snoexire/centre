import CoreLocation
import Foundation
import MapKit

enum NearbyBusinessLookup {
    static func nearestName(near location: CLLocation) async -> String? {
        try? await shops(near: location, radius: 100, limit: 1).first?.name
    }

    static func shops(near location: CLLocation, radius: Double, limit: Int) async throws -> [NearbyShop] {
        let request = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: radius)
        request.pointOfInterestFilter = MKPointOfInterestFilter(excluding: [
            .publicTransport, .parking, .atm, .evCharger, .park, .school,
            .university, .hospital, .police, .postOffice, .restroom, .fireStation,
            .mailbox, .library, .landmark, .nationalPark, .beach, .informationBooth,
            // Maps files guest houses and serviced flats as hotels; none are shops.
            .hotel, .campground, .rvPark, .bank, .conventionCenter, .marina,
            .castle, .fortress, .nationalMonument
        ])
        let response = try await MKLocalSearch(request: request).start()
        // Maps can also return uncategorized buildings and street addresses.
        let shops = response.mapItems.compactMap { item -> NearbyShop? in
            guard let category = item.pointOfInterestCategory,
                  let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { return nil }
            let distance = item.location.distance(from: location)
            guard distance <= radius else { return nil }
            let coordinate = item.location.coordinate
            return NearbyShop(
                name: name, distance: distance, googlePlaceID: nil, source: .apple,
                latitude: coordinate.latitude, longitude: coordinate.longitude,
                category: ShopCategory.centreCategory(for: category.rawValue)
            )
        }
        return Array(shops.sorted { $0.distance < $1.distance }.prefix(limit))
    }

    nonisolated static func nearest(_ candidates: [(name: String?, distance: Double)]) -> String? {
        named(candidates, limit: 1).first?.name
    }

    nonisolated private static func named(
        _ candidates: [(name: String?, distance: Double)], limit: Int
    ) -> [NearbyShop] {
        let shops = candidates.compactMap { candidate -> NearbyShop? in
            guard let name = candidate.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { return nil }
            return NearbyShop(name: name, distance: candidate.distance, googlePlaceID: nil, source: .apple)
        }
        return Array(shops.sorted { $0.distance < $1.distance }.prefix(limit))
    }
}
