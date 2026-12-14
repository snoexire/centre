import CoreLocation
import Foundation

// Places Centre learns from the user's own answers, on this iPhone only.
// Guide: Docs/Places.md.
//
// Two ways to learn, one store and one voting rule:
// • By name, for card payments: "LWSCC" answered "LWS — Canteen".
// • By spot, for Octopus, vending machines and any precise location:
//   answers within 25 m of each other form a spot, and its pin is the
//   median of those taps, so it moves toward where people really pay.
//
// Voting: an answer adds 1 vote to itself and takes 1 from every other
// answer for the same name or spot (answers at 0 are dropped, so one
// wrong tap never flips a habit). An answer is confirmed at 3 votes and
// stays confirmed until it falls to 0.
// • Name: a confirmed answer is filled in automatically.
// • Spot: a confirmed answer with 2/3 of the votes is listed first in
//   "What was it for?"; with 10 votes and 80% it is filled in, and the
//   user can still change it.
// Confirmed answers are sent to Centre once (PlaceReporter).
enum LearnedPlaces {
    static let key = "centre.learnedPlaces"
    static var defaults: UserDefaults = .standard

    // MARK: Rules (change them here)

    nonisolated static let confirmationsNeeded = 3
    nonisolated static let listFirstShare = 2.0 / 3.0
    nonisolated static let fillInVotes = 10
    nonisolated static let fillInShare = 0.8

    // Shortcut locations of ±100 m are too vague to teach a spot.
    static let maximumTapAccuracy: CLLocationAccuracy = 50
    // Taps this close to a spot's pin belong to that spot.
    static let spotRadius: CLLocationDistance = 25
    // Only recent taps move the pin.
    static let maximumTapsPerSpot = 20

    static let maximumMerchants = 300
    static let maximumSpots = 200

    // MARK: - Learning from an answer

    // One answer from "What was it for?" or Edit expense. Pass the merchant
    // only when the payment names one (cards; never Octopus).
    static func learn(
        _ choice: CentrePlaceChoice,
        merchant: String?,
        latitude: Double?,
        longitude: Double?,
        accuracy: Double?
    ) {
        if let merchant {
            rememberMerchant(merchant: merchant, group: choice.group, service: choice.service)
        }
        learnSpot(choice, latitude: latitude, longitude: longitude, accuracy: accuracy)
    }

    // MARK: - By name (card payments)

    nonisolated struct LearnedMerchant: Equatable {
        let name: String
        let group: CentrePlaceGroup
        let service: CentrePlaceService
    }

    // "KPayHKG*SOCIAL CORNER, Ma Liu Shui, Sha Tin" → "SOCIAL CORNER":
    // drops the payment processor prefix and the address after the comma.
    static func normalizedName(_ merchant: String) -> String? {
        var text = Substring(merchant.uppercased())
        if let comma = text.firstIndex(of: ",") {
            text = text[..<comma]
        }
        if let star = text.lastIndex(of: "*") {
            text = text[text.index(after: star)...]
        }
        let name = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return name.count >= 3 ? name : nil
    }

    // The confirmed place for a card merchant, or nil to ask the user.
    static func merchantPlace(for merchant: String) -> CentrePlaceChoice? {
        guard let name = normalizedName(merchant) else { return nil }
        return load().merchants.first { $0.name == name }
            .flatMap { strongest($0.votes) }?.choice
    }

    static func rememberMerchant(
        merchant: String,
        group: CentrePlaceGroup,
        service: CentrePlaceService
    ) {
        guard let name = normalizedName(merchant) else { return }
        var store = load()
        var entry = store.merchants.firstIndex { $0.name == name }
            .map { store.merchants.remove(at: $0) }
            ?? Merchant(name: name, votes: [])
        entry.votes = vote(entry.votes, for: CentrePlaceChoice(group: group, service: service))
        store.merchants.append(entry)
        save(store)
    }

    static var unsentMerchants: [LearnedMerchant] {
        load().merchants.flatMap { merchant in
            merchant.votes.filter(\.readyToSend).compactMap { vote in
                vote.choice.map {
                    LearnedMerchant(name: merchant.name, group: $0.group, service: $0.service)
                }
            }
        }
    }

    static func markMerchantsSent(_ sent: [LearnedMerchant], at date: Date = Date()) {
        let names = Set(sent.map(\.name))
        var store = load()
        for index in store.merchants.indices where names.contains(store.merchants[index].name) {
            store.merchants[index].votes = markSent(store.merchants[index].votes, at: date) { _ in true }
        }
        save(store)
    }

    // MARK: - By spot (Octopus, vending machines, precise locations)

    nonisolated enum Strength: Equatable {
        case listedFirst
        case filledIn
    }

    nonisolated struct SpotSuggestion: Equatable {
        let choice: CentrePlaceChoice
        let strength: Strength
    }

    nonisolated struct LearnedVendingMachine: Equatable {
        let id: String
        let group: CentrePlaceGroup
        let latitude: Double
        let longitude: Double
    }

    // Returns true when the tap was precise enough to count.
    @discardableResult
    static func learnSpot(
        _ choice: CentrePlaceChoice,
        latitude: Double?,
        longitude: Double?,
        accuracy: Double?
    ) -> Bool {
        guard let location = PaymentImportService.validLocation(
                  latitude: latitude,
                  longitude: longitude,
                  accuracy: accuracy
              ),
              location.accuracy <= maximumTapAccuracy else {
            return false
        }

        let tap = Tap(latitude: location.latitude, longitude: location.longitude)
        var store = load()
        var spot = nearestSpot(in: store.spots, to: tap.location, within: spotRadius)
            .map { store.spots.remove(at: $0) }
            ?? Spot(id: "learned-spot-\(UUID().uuidString.lowercased())", taps: [], votes: [])
        spot.taps = Array((spot.taps + [tap]).suffix(maximumTapsPerSpot))
        spot.votes = vote(spot.votes, for: choice)
        store.spots.append(spot)
        save(store)
        return true
    }

    // What the user usually answers where this payment was made.
    static func spotSuggestion(
        latitude: Double?,
        longitude: Double?,
        accuracy: Double?
    ) -> SpotSuggestion? {
        guard let point = CentrePlaceMatcher.usableLocation(
            latitude: latitude, longitude: longitude, accuracy: accuracy
        ) else { return nil }

        let spots = load().spots
        guard let index = nearestSpot(
                  in: spots, to: point, within: spotRadius + point.horizontalAccuracy
              ),
              let top = strongest(spots[index].votes),
              let choice = top.choice else {
            return nil
        }

        let total = spots[index].votes.reduce(0) { $0 + $1.count }
        let share = Double(top.count) / Double(max(total, 1))
        if top.count >= fillInVotes, share >= fillInShare {
            return SpotSuggestion(choice: choice, strength: .filledIn)
        }
        if share >= listFirstShare {
            return SpotSuggestion(choice: choice, strength: .listedFirst)
        }
        return nil
    }

    // The merchant text and category to save for a new payment made at a
    // spot whose answer is filled in, or nil to ask the user.
    static func spotClassification(
        merchant: String,
        latitude: Double?,
        longitude: Double?,
        accuracy: Double?
    ) -> (merchant: String, category: String)? {
        guard let suggestion = spotSuggestion(
                  latitude: latitude, longitude: longitude, accuracy: accuracy
              ),
              suggestion.strength == .filledIn else {
            return nil
        }
        return (
            ExpensePlaceAnnotation.applying(
                group: suggestion.choice.group,
                service: suggestion.choice.service.rawValue,
                preserving: merchant
            ),
            suggestion.choice.service.category
        )
    }

    // Spots as places for matching and the place lists. A spot becomes a
    // place only once an answer there is confirmed, so one wrong tap never
    // adds a pin. It offers its confirmed services, strongest first, except
    // those a built-in pin already offers within 25 m.
    static var spotPlaces: [CentrePlace] {
        load().spots.compactMap { spot in
            guard let group = strongest(spot.votes)?.choice?.group else {
                return nil
            }
            let center = spot.center
            let covered = Set(
                CentrePlaceCatalog.bundledPlaces
                    .filter {
                        center.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))
                            < spotRadius
                    }
                    .flatMap(\.services)
            )
            let services = spot.votes
                .filter(\.confirmed)
                .sorted { $0.count > $1.count }
                .compactMap(\.choice)
                .filter { $0.group == group && !covered.contains($0.service) }
                .map(\.service)
            guard let first = services.first else { return nil }

            return CentrePlace(
                id: spot.id,
                name: first == .vendingMachine
                    ? "\(group.shortName) Vending Machine"
                    : "\(group.shortName) \(first.rawValue)",
                group: group,
                latitude: center.coordinate.latitude,
                longitude: center.coordinate.longitude,
                matchingRadius: spotRadius,
                services: services
            )
        }
    }

    // Confirmed vending machine spots not yet sent to Centre.
    static var unsentVendingMachines: [LearnedVendingMachine] {
        load().spots.compactMap { spot in
            guard let vote = spot.votes.first(where: { $0.readyToSend && $0.isVending }),
                  let group = vote.choice?.group else {
                return nil
            }
            let center = spot.center.coordinate
            return LearnedVendingMachine(
                id: spot.id, group: group, latitude: center.latitude, longitude: center.longitude
            )
        }
    }

    static func markVendingMachinesSent(_ sent: [LearnedVendingMachine], at date: Date = Date()) {
        let ids = Set(sent.map(\.id))
        var store = load()
        for index in store.spots.indices where ids.contains(store.spots[index].id) {
            store.spots[index].votes = markSent(store.spots[index].votes, at: date, where: \.isVending)
        }
        save(store)
    }

    static func forgetAll() {
        BrandSpots.forgetAll()
        TopUpPayees.forgetAll()
        defaults.removeObject(forKey: key)
        defaults.removeObject(forKey: legacyMerchantsKey)
        defaults.removeObject(forKey: legacyVendingKey)
    }

    // MARK: - Votes (shared by names and spots)

    private struct Vote: Codable {
        let group: String
        let service: String
        var count = 1
        var confirmed = false
        var sentAt: Date?

        var choice: CentrePlaceChoice? {
            guard let group = CentrePlaceGroup(rawValue: group),
                  let service = CentrePlaceService(rawValue: service) else {
                return nil
            }
            return CentrePlaceChoice(group: group, service: service)
        }

        var isVending: Bool { service == CentrePlaceService.vendingMachine.rawValue }

        var readyToSend: Bool {
            sentAt == nil && count >= LearnedPlaces.confirmationsNeeded
        }
    }

    // One vote for `choice`, one fewer for every other answer. The chosen
    // answer moves to the end, so the latest answer wins a tie.
    private static func vote(_ votes: [Vote], for choice: CentrePlaceChoice) -> [Vote] {
        var others = votes
        var chosen = Vote(group: choice.group.rawValue, service: choice.service.rawValue, count: 0)
        if let index = others.firstIndex(where: {
            $0.group == chosen.group && $0.service == chosen.service
        }) {
            chosen = others.remove(at: index)
        }
        chosen.count += 1
        if chosen.count >= confirmationsNeeded { chosen.confirmed = true }

        for index in others.indices { others[index].count -= 1 }
        others.removeAll { $0.count <= 0 }
        return others + [chosen]
    }

    // The confirmed answer with the most votes; the later one on a tie.
    private static func strongest(_ votes: [Vote]) -> Vote? {
        var best: Vote?
        for vote in votes where vote.confirmed && vote.choice != nil {
            if vote.count >= (best?.count ?? 1) { best = vote }
        }
        return best
    }

    private static func markSent(
        _ votes: [Vote],
        at date: Date,
        where include: (Vote) -> Bool
    ) -> [Vote] {
        votes.map { vote in
            var vote = vote
            if vote.readyToSend, include(vote) { vote.sentAt = date }
            return vote
        }
    }

    // MARK: - Storage

    private struct Merchant: Codable {
        let name: String
        var votes: [Vote]
    }

    private struct Tap: Codable {
        let latitude: Double
        let longitude: Double

        var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
    }

    private struct Spot: Codable {
        let id: String
        var taps: [Tap]
        var votes: [Vote]

        // The median of the taps, so one tap from the wrong building
        // barely moves the pin.
        var center: CLLocation {
            CLLocation(
                latitude: Self.median(taps.map(\.latitude)),
                longitude: Self.median(taps.map(\.longitude))
            )
        }

        private static func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            guard !sorted.isEmpty else { return 0 }
            let middle = sorted.count / 2
            return sorted.count.isMultiple(of: 2)
                ? (sorted[middle - 1] + sorted[middle]) / 2
                : sorted[middle]
        }
    }

    // Newest last: learning moves an entry to the end.
    private struct Store: Codable {
        var merchants: [Merchant] = []
        var spots: [Spot] = []
    }

    private static func nearestSpot(
        in spots: [Spot],
        to point: CLLocation,
        within distance: CLLocationDistance
    ) -> Int? {
        spots.indices
            .map { (index: $0, distance: point.distance(from: spots[$0].center)) }
            .filter { $0.distance <= distance }
            .min { $0.distance < $1.distance }?
            .index
    }

    private static func load() -> Store {
        guard let data = defaults.data(forKey: key) else { return migrateLegacy() }
        return (try? JSONDecoder().decode(Store.self, from: data)) ?? Store()
    }

    private static func save(_ store: Store) {
        var store = store
        // Over the limit, the weakest go first, the oldest among equals.
        store.merchants = trimmed(store.merchants, to: maximumMerchants) {
            $0.votes.reduce(0) { $0 + $1.count }
        }
        store.spots = trimmed(store.spots, to: maximumSpots) {
            $0.votes.reduce(0) { $0 + $1.count }
        }
        if let data = try? JSONEncoder().encode(store) {
            defaults.set(data, forKey: key)
        }
    }

    private static func trimmed<Item>(
        _ items: [Item],
        to limit: Int,
        strength: (Item) -> Int
    ) -> [Item] {
        var items = items
        while items.count > limit,
              let index = items.indices.min(by: { strength(items[$0]) < strength(items[$1]) }) {
            items.remove(at: index)
        }
        return items
    }

    // MARK: - Moving data from older versions

    // Before Dec 2026, names and vending machines were stored separately.
    static let legacyMerchantsKey = "centre.learnedMerchants"
    static let legacyVendingKey = "centre.learnedVendingMachines"

    private struct LegacyMerchant: Decodable {
        let name: String
        let group: String
        let service: String
        let count: Int?
        let confirmed: Bool?
        let sentAt: Date?
    }

    private struct LegacyVendingMachine: Decodable {
        let id: String
        let group: String
        let latitude: Double
        let longitude: Double
        let sentAt: Date?
    }

    // Runs once: copies old data into the new store, then removes the old keys.
    private static func migrateLegacy() -> Store {
        let oldMerchants = defaults.data(forKey: legacyMerchantsKey)
        let oldMachines = defaults.data(forKey: legacyVendingKey)
        guard oldMerchants != nil || oldMachines != nil else { return Store() }

        var store = Store()
        let merchants = oldMerchants
            .flatMap { try? JSONDecoder().decode([LegacyMerchant].self, from: $0) } ?? []
        for old in merchants {
            // Before counting, every saved choice was already used for auto-fill.
            let count = old.count ?? confirmationsNeeded
            let vote = Vote(
                group: old.group,
                service: old.service,
                count: count,
                confirmed: count >= confirmationsNeeded || old.confirmed == true,
                sentAt: old.sentAt
            )
            if let index = store.merchants.firstIndex(where: { $0.name == old.name }) {
                store.merchants[index].votes.append(vote)
            } else {
                store.merchants.append(Merchant(name: old.name, votes: [vote]))
            }
        }

        let machines = oldMachines
            .flatMap { try? JSONDecoder().decode([LegacyVendingMachine].self, from: $0) } ?? []
        for old in machines {
            store.spots.append(Spot(
                id: old.id,
                taps: [Tap(latitude: old.latitude, longitude: old.longitude)],
                // Old pins were already offered, so they count as confirmed.
                votes: [Vote(
                    group: old.group,
                    service: CentrePlaceService.vendingMachine.rawValue,
                    count: confirmationsNeeded,
                    confirmed: true,
                    sentAt: old.sentAt
                )]
            ))
        }

        save(store)
        defaults.removeObject(forKey: legacyMerchantsKey)
        defaults.removeObject(forKey: legacyVendingKey)
        return store
    }
}
