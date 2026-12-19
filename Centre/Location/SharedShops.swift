import CloudKit
import CoreLocation
import Foundation

@MainActor
protocol SharedShopDatabase {
    func isAvailable() async -> Bool
    func save(_ records: [CKRecord]) async throws -> Set<CKRecord.ID>
    func query(near location: CLLocation) async throws -> [SharedShops.Vote]
}

/// Names picked for Octopus payments. Creator IDs are only used while
/// checking agreement. The phone caches the resulting shops.
@MainActor
final class SharedShops {
    static let shared = SharedShops()
    private static let sentKey = "centre.sharedShops.sent"
    private static let unsentKey = "centre.sharedShops.unsent"
    private static let tilesKey = "centre.sharedShops.tiles"

    private let database: any SharedShopDatabase
    private let defaults: UserDefaults
    private let enabled: @MainActor () -> Bool
    private let now: () -> Date
    private var sending = false

    init(database: (any SharedShopDatabase)? = nil, defaults: UserDefaults = .standard,
         enabled: @escaping @MainActor () -> Bool = { PlaceReporter.isEnabled },
         now: @escaping () -> Date = { .now }) {
        self.database = database ?? CloudKitShopDatabase()
        self.defaults = defaults
        self.enabled = enabled
        self.now = now
    }

    nonisolated struct Shop: Codable {
        let name: String
        let category: String?
        let latitude: Double
        let longitude: Double

        var nameKey: String { SharedShops.key(name) }
        var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
    }

    nonisolated static func key(_ name: String) -> String {
        name.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
            .lowercased().filter { $0.isLetter || $0.isNumber }
    }

    nonisolated static func tileKey(_ point: CLLocationCoordinate2D) -> String {
        String(format: "%.3f,%.3f", point.latitude, point.longitude)
    }

    nonisolated static func rounded(_ value: Double) -> Double {
        (value * 10_000).rounded() / 10_000
    }

    // MARK: - Sending

    nonisolated static func submission(_ shop: NearbyShop, at payment: CLLocation) -> (shop: Shop, key: String)? {
        guard shop.source != .google || shop.keptName != nil else { return nil }
        let trimmed = shop.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = String(trimmed.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
        var point = payment.coordinate
        // A kept name never makes Google's coordinates shareable.
        if shop.source != .google, let latitude = shop.latitude, let longitude = shop.longitude {
            point = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
        guard CLLocationCoordinate2DIsValid(point) else { return nil }
        let entry = Shop(name: name, category: shop.category,
                         latitude: rounded(point.latitude), longitude: rounded(point.longitude))
        guard !entry.nameKey.isEmpty else { return nil }
        return (entry, "\(entry.nameKey):\(tileKey(point))")
    }

    nonisolated private struct Pending: Codable {
        let id: UUID
        let key: String
        let shop: Shop

        func record(version: String) -> CKRecord {
            // Retrying a lost response writes the same record again.
            let record = CKRecord(recordType: "SharedShop", recordID: CKRecord.ID(recordName: id.uuidString))
            record["name"] = shop.name
            record["nameKey"] = shop.nameKey
            record["category"] = shop.category
            record["location"] = shop.location
            record["appVersion"] = version
            return record
        }
    }

    private var pending: [Pending] {
        get {
            guard let data = defaults.data(forKey: Self.unsentKey) else { return [] }
            return (try? JSONDecoder().decode([Pending].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue.suffix(200)) {
                defaults.set(data, forKey: Self.unsentKey)
            }
        }
    }

    private var sent: [String] { defaults.stringArray(forKey: Self.sentKey) ?? [] }

    func report(_ shop: NearbyShop, at location: CLLocation) {
        guard enabled(), let entry = Self.submission(shop, at: location), !sent.contains(entry.key) else { return }
        let queue = pending
        if !queue.contains(where: { $0.key == entry.key }) {
            pending = queue + [Pending(id: UUID(), key: entry.key, shop: entry.shop)]
        }
        Task { await sendPending() }
    }

    func sendPending() async {
        guard !sending, enabled(), !pending.isEmpty else { return }
        sending = true
        defer { sending = false }
        guard await database.isAvailable() else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        // Picks can arrive while saving. Drain those too, without immediately
        // retrying a record that failed in a partially successful batch.
        var attempted = Set<UUID>()
        while enabled(), !Task.isCancelled {
            let batch = pending.filter { !attempted.contains($0.id) }
            guard !batch.isEmpty else { return }
            let records = batch.map { $0.record(version: version) }
            guard let saved = try? await database.save(records) else { return }
            attempted.formUnion(batch.map(\.id))
            let keys = zip(batch, records).compactMap { saved.contains($1.recordID) ? $0.key : nil }
            defaults.set(Array((sent + keys).suffix(1_000)), forKey: Self.sentKey)
            pending.removeAll { keys.contains($0.key) }
        }
    }

    // MARK: - Agreement

    nonisolated struct Vote {
        let shop: Shop
        let creator: String
        let created: Date
    }

    nonisolated static func agreed(_ votes: [Vote], near location: CLLocation) -> [Shop] {
        // Check the radius locally too, before counting distinct creators.
        let nearby = votes.filter { $0.shop.location.distance(from: location) < 150 }
        return Dictionary(grouping: nearby, by: \.shop.nameKey).values.compactMap { group in
            guard Set(group.map(\.creator)).count >= 2 else { return nil }
            let shops = group.sorted { $0.created > $1.created }.map(\.shop)
            guard let name = mostCommon(shops.map(\.name)) else { return nil }
            return Shop(name: name, category: mostCommon(shops.compactMap(\.category)),
                        latitude: median(shops.map(\.latitude)), longitude: median(shops.map(\.longitude)))
        }
    }

    // The first spelling with the highest count wins. Input is newest first.
    nonisolated private static func mostCommon(_ values: [String]) -> String? {
        let counts = Dictionary(grouping: values, by: { $0 }).mapValues(\.count)
        return values.max { counts[$0, default: 0] < counts[$1, default: 0] }
    }

    nonisolated private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }

    // A dense tile can require thousands of name comparisons.
    @concurrent
    nonisolated static func merge(_ shops: [NearbyShop], shared: [NearbyShop]) async -> [NearbyShop] {
        var result = shops
        for shop in shared {
            if result.contains(where: { MerchantNameMatcher.sameShop($0.displayName, shop.displayName) }) { continue }
            result.append(shop)
        }
        return result
    }

    // MARK: - Nearby shops

    nonisolated private struct Tile: Codable {
        let fetched: Date
        let shops: [Shop]
    }

    func nearby(_ location: CLLocation) async -> [NearbyShop] {
        guard CLLocationCoordinate2DIsValid(location.coordinate), !Task.isCancelled else { return [] }
        let key = "\(Self.tilesKey).\(Self.tileKey(location.coordinate))"
        let shops: [Shop]
        if let data = defaults.data(forKey: key),
           let tile = try? JSONDecoder().decode(Tile.self, from: data),
           now().timeIntervalSince(tile.fetched) < 3 * 24 * 60 * 60 {
            shops = tile.shops
        } else {
            guard let votes = await query(location), !Task.isCancelled else { return [] }
            shops = Self.agreed(votes, near: location)
            cache(shops, for: key)
        }
        // Even in the same tile the payment can be on a different street.
        return shops.compactMap { shop in
            let distance = location.distance(from: shop.location)
            guard distance <= 100 else { return nil }
            return NearbyShop(name: shop.name, distance: distance, googlePlaceID: nil, source: .listed,
                              latitude: shop.latitude, longitude: shop.longitude,
                              category: shop.category, keptName: shop.name)
        }
    }

    private func cache(_ shops: [Shop], for key: String) {
        guard let data = try? JSONEncoder().encode(Tile(fetched: now(), shops: shops)) else { return }
        var keys = defaults.stringArray(forKey: Self.tilesKey) ?? []
        keys.removeAll { $0 == key }
        keys.append(key)
        if keys.count > 200 { defaults.removeObject(forKey: keys.removeFirst()) }
        defaults.set(data, forKey: key)
        defaults.set(keys, forKey: Self.tilesKey)
    }

    // Closing the stream releases the picker even if iCloud ignores cancellation.
    // A successful empty answer is cacheable. A timeout or error isn't.
    private func query(_ location: CLLocation) async -> [Vote]? {
        let deadline = ContinuousClock.now + .seconds(3)
        let (answers, continuation) = AsyncStream<[Vote]>.makeStream()
        let request = Task { [database] in
            defer { continuation.finish() }
            guard await database.isAvailable(), !Task.isCancelled,
                  let votes = try? await database.query(near: location) else { return }
            continuation.yield(votes)
        }
        let timer = Task.detached {
            try await Task.sleep(until: deadline, clock: .continuous)
            continuation.finish()
        }
        defer {
            request.cancel()
            timer.cancel()
        }
        return await answers.first { _ in true }
    }
}

@MainActor
private struct CloudKitShopDatabase: SharedShopDatabase {
    private var container: CKContainer { CKContainer(identifier: PlaceReporter.containerID) }

    func isAvailable() async -> Bool {
        (try? await container.accountStatus()) == .available
    }

    func save(_ records: [CKRecord]) async throws -> Set<CKRecord.ID> {
        let (saved, _) = try await container.publicCloudDatabase.modifyRecords(
            saving: records, deleting: [], savePolicy: .allKeys, atomically: false
        )
        return Set(saved.compactMap { id, result in
            if case .success = result { id } else { nil }
        })
    }

    func query(near location: CLLocation) async throws -> [SharedShops.Vote] {
        let center = CLLocation(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        let predicate = NSPredicate(format: "distanceToLocation:fromLocation:(location, %@) < 150", center)
        let query = CKQuery(recordType: "SharedShop", predicate: predicate)
        let keys = ["name", "nameKey", "category", "location"]
        let database = container.publicCloudDatabase
        var page = try await database.records(matching: query, desiredKeys: keys, resultsLimit: 200)
        var matches = page.matchResults
        while let cursor = page.queryCursor, matches.count < 200 {
            try Task.checkCancellation()
            page = try await database.records(continuingMatchFrom: cursor, desiredKeys: keys,
                                              resultsLimit: 200 - matches.count)
            matches += page.matchResults
        }
        return try matches.compactMap { _, result in
            let record = try result.get()
            guard let creator = record.creatorUserRecordID?.recordName,
                  let name = record["name"] as? String, name.count <= 80,
                  let key = record["nameKey"] as? String, !key.isEmpty, key == SharedShops.key(name),
                  let point = record["location"] as? CLLocation,
                  CLLocationCoordinate2DIsValid(point.coordinate) else { return nil }
            // Public input must never turn a payment into a top-up.
            let category = (record["category"] as? String).flatMap {
                CentreOptions.categories.contains($0) && $0 != TopUpMerchants.category ? $0 : nil
            }
            let shop = SharedShops.Shop(name: name, category: category, latitude: point.coordinate.latitude,
                                        longitude: point.coordinate.longitude)
            return SharedShops.Vote(shop: shop, creator: creator, created: record.creationDate ?? .distantPast)
        }
    }
}
