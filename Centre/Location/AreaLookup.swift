import Foundation
import CoreLocation
import MapKit

// Names for places off campus, looked up with Apple Maps when a payment
// screen opens. Only shown as hints; nothing is saved or sent anywhere else.
enum AreaLookup {
    // Off-campus hints accept rougher locations than campus matching.
    static let maximumAccuracy: Double = 1000

    static func location(
        latitude: Double?,
        longitude: Double?,
        accuracy: Double?
    ) -> CLLocation? {
        guard let latitude, let longitude, let accuracy,
              latitude.isFinite, longitude.isFinite, accuracy.isFinite,
              abs(latitude) <= 90, abs(longitude) <= 180,
              accuracy > 0, accuracy <= maximumAccuracy else {
            return nil
        }
        return CLLocation(latitude: latitude, longitude: longitude)
    }

    // A general area such as "Central" or "Sha Tin".
    static func areaName(near location: CLLocation) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first else {
            return nil
        }
        return areaName(
            city: item.addressRepresentations?.cityName,
            region: item.addressRepresentations?.regionName,
            shortAddress: item.address?.shortAddress
        )
    }

    // The city name unless it only repeats the territory ("Hong Kong"),
    // then the short address.
    nonisolated static func areaName(
        city: String?,
        region: String?,
        shortAddress: String?
    ) -> String? {
        let city = city?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let city, !city.isEmpty,
           city.caseInsensitiveCompare("Hong Kong") != .orderedSame,
           city.caseInsensitiveCompare(region ?? "") != .orderedSame {
            return city
        }
        let short = shortAddress?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let short, !short.isEmpty { return short }
        return city?.isEmpty == false ? city : nil
    }

    // The nearest MTR station within a few hundred metres, for example
    // "Kowloon Tong". Falls back to the area name when none is found.
    static func stationOrArea(near location: CLLocation) async -> String? {
        let request = MKLocalPointsOfInterestRequest(
            center: location.coordinate,
            radius: 600
        )
        request.pointOfInterestFilter = MKPointOfInterestFilter(
            including: [.publicTransport]
        )
        if let response = try? await MKLocalSearch(request: request).start() {
            let stations = response.mapItems
                .compactMap { item -> (name: String, distance: Double)? in
                    guard let name = stationName(item.name) else { return nil }
                    return (name, item.location.distance(from: location))
                }
            if let nearest = stations.min(by: { $0.distance < $1.distance }) {
                return nearest.name
            }
        }
        return await areaName(near: location)
    }

    // "Kowloon Tong Station" → "Kowloon Tong". Bus stops and other
    // transport places are skipped.
    nonisolated static func stationName(_ name: String?) -> String? {
        guard var name = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              name.range(of: "station", options: .caseInsensitive) != nil
                || name.range(of: "MTR", options: .caseInsensitive) != nil else {
            return nil
        }
        for suffix in [" MTR Station", " Station", " MTR"]
        where name.lowercased().hasSuffix(suffix.lowercased()) {
            name = String(name.dropLast(suffix.count))
            break
        }
        for prefix in ["MTR "] where name.hasPrefix(prefix) {
            name = String(name.dropFirst(prefix.count))
        }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }
}
