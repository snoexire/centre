import CoreLocation
import Foundation

// Vending machine pins learned from the user's own payments, kept on this
// device only. Marking a precisely located payment as "Vending machine"
// saves its spot, so later payments there are suggested automatically.
enum LearnedVendingMachines {
    static let key = "centre.learnedVendingMachines"

    // Shortcut locations of ±100 m are too vague to pin a machine.
    static let maximumAccuracy: CLLocationAccuracy = 50

    // A known machine this close already covers the spot.
    static let minimumSpacing: CLLocationDistance = 15

    static let maximumCount = 100

    static var defaults: UserDefaults = .standard

    private struct Pin: Codable {
        let id: String
        let group: String
        let latitude: Double
        let longitude: Double
        var sharedAt: Date?
    }

    static var places: [CentrePlace] {
        loadPins().compactMap { pin in
            guard let group = CentrePlaceGroup(rawValue: pin.group) else { return nil }
            return CentrePlace(
                id: pin.id,
                name: "\(group.shortName) Vending Machine",
                group: group,
                latitude: pin.latitude,
                longitude: pin.longitude,
                matchingRadius: 25,
                services: [.vendingMachine]
            )
        }
    }

    // Returns true when a new pin was saved.
    @discardableResult
    static func learn(
        group: CentrePlaceGroup,
        latitude: Double?,
        longitude: Double?,
        accuracy: Double?
    ) -> Bool {
        guard let location = PaymentImportService.validLocation(
                  latitude: latitude,
                  longitude: longitude,
                  accuracy: accuracy
              ),
              location.accuracy <= maximumAccuracy else {
            return false
        }

        let spot = CLLocation(latitude: location.latitude, longitude: location.longitude)
        let alreadyKnown = (CentrePlaceCatalog.bundledPlaces + places).contains { place in
            place.services.contains(.vendingMachine)
                && spot.distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude))
                    < minimumSpacing
        }
        guard !alreadyKnown else { return false }

        var pins = loadPins()
        pins.append(
            Pin(
                id: "learned-vending-\(UUID().uuidString.lowercased())",
                group: group.rawValue,
                latitude: location.latitude,
                longitude: location.longitude
            )
        )
        // Oldest pins go first once the limit is reached.
        pins = Array(pins.suffix(maximumCount))

        return save(pins)
    }

    static var unshared: [CentrePlace] {
        let ids = Set(loadPins().filter { $0.sharedAt == nil }.map(\.id))
        return places.filter { ids.contains($0.id) }
    }

    static func markShared(_ shared: [CentrePlace], at date: Date = Date()) {
        let ids = Set(shared.map(\.id))
        save(loadPins().map { pin in
            var pin = pin
            if ids.contains(pin.id), pin.sharedAt == nil {
                pin.sharedAt = date
            }
            return pin
        })
    }

    @discardableResult
    private static func save(_ pins: [Pin]) -> Bool {
        guard let data = try? JSONEncoder().encode(pins) else { return false }
        defaults.set(data, forKey: key)
        return true
    }

    static func forgetAll() {
        defaults.removeObject(forKey: key)
    }

    private static func loadPins() -> [Pin] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Pin].self, from: data)) ?? []
    }
}
