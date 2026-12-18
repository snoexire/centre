import CoreLocation
import Foundation

/// Local choices for the Octopus shop picker, separate from shared place reports.
@MainActor
final class PickedShops {
    static let shared = PickedShops()
    private static let key = "centre.pickedShops"
    private static let maximumSpots = 300
    private static let maximumPicks = 5
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    nonisolated private struct Point: Codable {
        let latitude: Double
        let longitude: Double

        var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
    }

    nonisolated private struct Spot: Codable {
        let payment: Point
        var picks: [Pick] = []
    }

    nonisolated private struct Pick: Codable {
        let shop: SavedShop
        let count: Int
        let lastPicked: Date
    }

    nonisolated private enum SavedShop: Codable {
        case googlePlaceID(String)
        case named(name: String, point: Point?)

        init?(_ shop: NearbyShop) {
            // Even with a keepable name, a Google row's coordinates are Google's.
            if shop.source == .google {
                if let name = shop.keptName {
                    self = .named(name: name, point: nil)
                } else if let id = shop.googlePlaceID, !id.isEmpty {
                    self = .googlePlaceID(id)
                } else {
                    return nil
                }
            } else {
                var point: Point?
                if let latitude = shop.latitude, let longitude = shop.longitude {
                    point = Point(latitude: latitude, longitude: longitude)
                }
                self = .named(name: shop.displayName, point: point)
            }
        }

        func matches(_ shop: NearbyShop) -> Bool {
            switch self {
            case .googlePlaceID(let id): shop.googlePlaceID == id
            case .named(let name, _): MerchantNameMatcher.sameShop(name, shop.displayName)
            }
        }

        func listedShop(near location: CLLocation, at spot: Point) -> NearbyShop? {
            guard case let .named(name, point) = self else { return nil }
            return NearbyShop(
                name: name, distance: location.distance(from: (point ?? spot).location),
                googlePlaceID: nil, source: .listed, latitude: point?.latitude,
                longitude: point?.longitude, keptName: name
            )
        }
    }

    func record(_ shop: NearbyShop, at location: CLLocation) {
        guard let saved = SavedShop(shop) else { return }
        var spots = load()
        let coordinate = location.coordinate
        var spot = nearestSpot(in: spots, to: location).map { spots.remove(at: $0) }
            ?? Spot(payment: Point(latitude: coordinate.latitude, longitude: coordinate.longitude))

        // An exact ID takes precedence over a similarly named branch.
        let byID = spot.picks.firstIndex { pick in
            guard case let .googlePlaceID(id) = pick.shop else { return false }
            return id == shop.googlePlaceID
        }
        let previous = byID ?? spot.picks.firstIndex { $0.shop.matches(shop) }
        let count = previous.map { spot.picks.remove(at: $0).count } ?? 0

        // Move both the pick and the spot to the front, so the oldest drop off first.
        spot.picks.insert(Pick(shop: saved, count: count + 1, lastPicked: .now), at: 0)
        if spot.picks.count > Self.maximumPicks { spot.picks.removeLast() }
        spots.insert(spot, at: 0)
        if spots.count > Self.maximumSpots { spots.removeLast() }
        if let data = try? JSONEncoder().encode(spots) {
            defaults.set(data, forKey: Self.key)
        }
    }

    func order(_ shops: [NearbyShop], near location: CLLocation) -> [NearbyShop] {
        // Apple-only answers can arrive in distance order.
        let sorted = shops.sorted {
            ($0.category == nil ? 1 : 0, $0.distance) < ($1.category == nil ? 1 : 0, $1.distance)
        }
        let spots = load()
        guard let index = nearestSpot(in: spots, to: location) else { return sorted }
        let spot = spots[index]
        let picks = spot.picks.sorted { ($0.count, $0.lastPicked) > ($1.count, $1.lastPicked) }
        var promoted = Set<Int>()
        var result: [NearbyShop] = []
        for pick in picks {
            if let index = sorted.firstIndex(where: pick.shop.matches) {
                if promoted.insert(index).inserted { result.append(sorted[index]) }
            } else if let missing = pick.shop.listedShop(near: location, at: spot.payment) {
                result.append(missing)
            }
        }
        result += sorted.indices.filter { !promoted.contains($0) }.map { sorted[$0] }
        return result
    }

    private func nearestSpot(in spots: [Spot], to location: CLLocation) -> Int? {
        spots.indices
            .map { (index: $0, distance: location.distance(from: spots[$0].payment.location)) }
            .filter { $0.distance <= LearnedPlaces.spotRadius }
            .min { $0.distance < $1.distance }?.index
    }

    private func load() -> [Spot] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([Spot].self, from: data)) ?? []
    }
}
