import CoreLocation
import Foundation

// Local hints for Octopus purchases. Only a saved card payment can start
// a spot. Choosing a hint can refine that pin, but never teaches a campus place.
enum BrandSpots {
    static let key = "centre.brandSpots"
    static var defaults: UserDefaults = .standard
    private static let maximumSpots = 300
    private static let lifetime: TimeInterval = 365 * 24 * 60 * 60

    nonisolated struct Tap: Codable {
        let latitude: Double
        let longitude: Double
    }

    nonisolated struct Spot: Codable, Identifiable {
        let id: UUID
        let name: String
        let category: String
        var taps: [Tap]
        var lastSeen: Date

        var center: CLLocation {
            CLLocation(
                latitude: Self.median(taps.map(\.latitude)),
                longitude: Self.median(taps.map(\.longitude))
            )
        }

        private static func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            let middle = sorted.count / 2
            return sorted.count.isMultiple(of: 2)
                ? (sorted[middle - 1] + sorted[middle]) / 2
                : sorted[middle]
        }
    }

    static func learn(from expense: CentreExpense) {
        guard expense.paymentSourceLabel != nil,
              ExpensePlaceAnnotation.place(in: expense.merchant) == nil,
              let brand = BrandMerchants.match(for: expense.merchant), brand.kind == .shop,
              let location = PaymentImportService.validLocation(
                  latitude: expense.latitude, longitude: expense.longitude, accuracy: expense.locationAccuracy
              ),
              location.accuracy <= LearnedPlaces.maximumTapAccuracy else { return }

        let point = CLLocation(latitude: location.latitude, longitude: location.longitude)
        var spots = load()
        let nearest = spots.indices
            .filter { spots[$0].name == brand.name }
            .map { (index: $0, distance: point.distance(from: spots[$0].center)) }
            .min { $0.distance < $1.distance }
        if let nearest, nearest.distance <= LearnedPlaces.spotRadius {
            addTap(to: &spots[nearest.index], at: point, date: expense.date)
        } else {
            spots.append(Spot(
                id: UUID(), name: brand.name, category: brand.category,
                taps: [Tap(latitude: location.latitude, longitude: location.longitude)],
                lastSeen: expense.date
            ))
        }
        save(spots)
    }

    static func suggestions(latitude: Double?, longitude: Double?, accuracy: Double?) -> [Spot] {
        guard let point = CentrePlaceMatcher.usableLocation(
            latitude: latitude, longitude: longitude, accuracy: accuracy
        ) else { return [] }

        let radius = LearnedPlaces.spotRadius + min(point.horizontalAccuracy, LearnedPlaces.maximumTapAccuracy)
        let nearby = load()
            .map { (spot: $0, distance: point.distance(from: $0.center)) }
            .filter { $0.distance <= radius }
            .sorted { $0.distance < $1.distance }
        var seen = Set<String>()
        return Array(nearby.map(\.spot).filter { seen.insert($0.name).inserted }.prefix(3))
    }

    // The suggestion identifies the nearest pin for this brand, even when
    // the payment's accuracy put it outside the 25 m card clustering radius.
    // Only a precise location (50 m or better) moves the pin.
    static func confirm(_ suggestion: Spot, for expense: CentreExpense) {
        guard let point = CentrePlaceMatcher.usableLocation(
            latitude: expense.latitude, longitude: expense.longitude, accuracy: expense.locationAccuracy
        ), point.horizontalAccuracy <= LearnedPlaces.maximumTapAccuracy else { return }
        var spots = load()
        guard let index = spots.firstIndex(where: { $0.id == suggestion.id }) else { return }
        addTap(to: &spots[index], at: point, date: expense.date)
        save(spots)
    }

    private static func addTap(to spot: inout Spot, at point: CLLocation, date: Date) {
        let tap = Tap(latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
        spot.taps = Array((spot.taps + [tap]).suffix(LearnedPlaces.maximumTapsPerSpot))
        spot.lastSeen = max(spot.lastSeen, date)
    }

    // MARK: - Storage

    static func forgetAll() {
        defaults.removeObject(forKey: key)
    }

    private static func load() -> [Spot] {
        guard let data = defaults.data(forKey: key),
              let spots = try? JSONDecoder().decode([Spot].self, from: data) else { return [] }
        let cutoff = Date().addingTimeInterval(-lifetime)
        let current = spots.filter { $0.lastSeen > cutoff && !$0.taps.isEmpty }
        if current.count != spots.count { save(current) }
        return current
    }

    private static func save(_ spots: [Spot]) {
        let recent = spots.count <= maximumSpots
            ? spots
            : Array(spots.sorted { $0.lastSeen < $1.lastSeen }.suffix(maximumSpots))
        if let data = try? JSONEncoder().encode(recent) {
            defaults.set(data, forKey: key)
        }
    }
}
