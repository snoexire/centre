import CloudKit
import CoreLocation
import Foundation
import Testing
@testable import Centre

@MainActor
@Suite("Shared shops")
struct SharedShopsTests {
    @MainActor
    private final class Database: SharedShopDatabase {
        var available = true
        var votes: [SharedShops.Vote] = []
        var queries = 0
        var failQuery = false
        var slow = false
        var batches: [[CKRecord]] = []
        var failSave = false
        var rejected: String?
        var enabled = true
        var now = Date()

        func isAvailable() async -> Bool { available }

        func save(_ records: [CKRecord]) async throws -> Set<CKRecord.ID> {
            batches.append(records)
            if failSave { throw URLError(.notConnectedToInternet) }
            return Set(records.filter { $0["name"] as? String != rejected }.map(\.recordID))
        }

        func query(near location: CLLocation) async throws -> [SharedShops.Vote] {
            queries += 1
            if failQuery { throw URLError(.notConnectedToInternet) }
            if slow {
                // A request that ignores cancellation must not hold up the picker.
                await Task { try? await Task.sleep(for: .seconds(8)) }.value
            }
            return votes
        }
    }

    private let payment = CLLocation(latitude: 22.3, longitude: 114.1)
    private let database = Database()
    private let suite = "SharedShopsTests.\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }

    private func store() -> SharedShops {
        SharedShops(database: database, defaults: defaults, enabled: { database.enabled },
                    now: { database.now })
    }

    private func listed(_ name: String) -> NearbyShop {
        NearbyShop(name: name, distance: 0, googlePlaceID: nil, source: .listed, keptName: name)
    }

    private func vote(_ creator: String, _ name: String = "Café Blue", category: String? = nil,
                      latitude: Double = 22.3, longitude: Double = 114.1, time: Double = 0) -> SharedShops.Vote {
        let shop = SharedShops.Shop(name: name, category: category, latitude: latitude, longitude: longitude)
        return SharedShops.Vote(shop: shop, creator: creator, created: Date(timeIntervalSince1970: time))
    }

    @Test("Five records by one creator do not count as agreement, even with another creator outside 150 m")
    func creators() {
        var votes = Array(repeating: vote("one"), count: 5)
        #expect(SharedShops.agreed(votes, near: payment).isEmpty)
        votes.append(vote("two", latitude: 22.302))
        #expect(SharedShops.agreed(votes, near: payment).isEmpty)
        votes.append(vote("two", "CAFE-BLUE", time: 10))
        #expect(SharedShops.agreed(votes, near: payment).map(\.name) == ["Café Blue"])
    }

    @Test("The newest spelling breaks frequency ties, with median coordinates and the most common known category")
    func agreement() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        database.votes = [
            vote("a", category: "Food", latitude: 22.3002, longitude: 114.1004, time: 1),
            vote("b", "Cafe Blue", latitude: 22.3004, longitude: 114.1001, time: 4),
            vote("c", "Cafe Blue", category: "Food", latitude: 22.3008, longitude: 114.1, time: 2),
            vote("d", category: "Shopping", latitude: 22.3, longitude: 114.1003, time: 3)
        ]
        let shops = await store().nearby(payment)
        let shop = try #require(shops.first)
        #expect(shops.count == 1)
        #expect(shop.name == "Cafe Blue")
        #expect(shop.keptName == shop.name)
        #expect(shop.source == .listed)
        #expect(shop.googlePlaceID == nil)
        #expect(shop.category == "Food")
        #expect(abs(try #require(shop.latitude) - 22.3003) < 0.000001)
        #expect(abs(try #require(shop.longitude) - 114.1002) < 0.000001)
        #expect((30...45).contains(shop.distance))
    }

    @Test("Google-only shops never enter the queue or the sent list")
    func googleOnly() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let shared = store()
        let shop = NearbyShop(name: "Private listing", distance: 5, googlePlaceID: "google-id", source: .google)
        shared.report(shop, at: payment)
        await shared.sendPending()
        #expect(defaults.data(forKey: "centre.sharedShops.unsent") == nil)
        #expect(defaults.stringArray(forKey: "centre.sharedShops.sent") == nil)
        #expect(database.batches.isEmpty)
    }

    @Test("A Google row shares only its kept name, Centre category and rounded payment spot with key and version")
    func payload() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let shared = store()
        let shop = NearbyShop(name: "Private listing", distance: 10, googlePlaceID: "google-id", source: .google,
                              latitude: 22.30111, longitude: 114.10111, category: "Food", keptName: " Café-Blue!\n")
        let location = CLLocation(latitude: 22.30056, longitude: 114.10082)
        shared.report(shop, at: location)
        let data = try #require(defaults.data(forKey: "centre.sharedShops.unsent"))
        let json = String(decoding: data, as: UTF8.self)
        for privateValue in ["Private listing", "google-id", "22.30111", "114.10111"] {
            #expect(!json.contains(privateValue))
        }
        await shared.sendPending()
        let record = try #require(database.batches.first?.first)
        #expect(record.recordType == "SharedShop")
        #expect(Set(record.allKeys()) == ["name", "nameKey", "category", "location", "appVersion"])
        #expect(record["name"] as? String == "Café-Blue!")
        #expect(record["nameKey"] as? String == "cafeblue")
        #expect(record["category"] as? String == "Food")
        let point = try #require(record["location"] as? CLLocation)
        #expect(point.coordinate.latitude == 22.3006)
        #expect(point.coordinate.longitude == 114.1008)
        #expect(defaults.stringArray(forKey: "centre.sharedShops.sent") == ["cafeblue:22.301,114.101"])
    }

    @Test("Apple and listed pins use their own spot, typed names are bounded and use the payment")
    func rounding() throws {
        for source in [NearbyShop.Source.apple, .listed] {
            let shop = NearbyShop(name: "萬 寧", distance: 50, googlePlaceID: nil, source: source,
                                  latitude: 22.30049, longitude: 114.10068)
            let entry = try #require(SharedShops.submission(shop, at: payment))
            #expect(entry.shop.latitude == 22.3005)
            #expect(entry.shop.longitude == 114.1007)
            #expect(entry.key == "萬寧:22.300,114.101")
        }
        let long = String(repeating: "茶", count: 90)
        let typed = try #require(SharedShops.submission(listed(" \(long) "), at: payment))
        #expect(typed.shop.name.count == 80)
        #expect(typed.shop.location.distance(from: payment) < 0.01)
        #expect(SharedShops.submission(listed(" \n... "), at: payment) == nil)
    }

    @Test("The switch blocks new reports and retries but leaves downloads available")
    func disabled() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let shared = store()
        database.available = false
        shared.report(listed("Bakery"), at: payment)
        await shared.sendPending()
        #expect(database.batches.isEmpty)
        #expect(await shared.nearby(payment).isEmpty)
        #expect(database.queries == 0)

        database.enabled = false
        database.available = true
        shared.report(listed("Shop"), at: payment)
        await shared.sendPending()
        #expect(database.batches.isEmpty)
        database.votes = [vote("a"), vote("b")]
        #expect(await shared.nearby(payment).count == 1)
        database.enabled = true
        await shared.sendPending()
        #expect(database.batches.flatMap { $0 }.compactMap { $0["name"] as? String } == ["Bakery"])
    }

    @Test("Failed records survive reopening, retry under the same IDs, and send once per name and spot")
    func retry() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let shared = store()
        database.failSave = true
        shared.report(listed("Café Blue"), at: payment)
        shared.report(listed("Cafe-Blue"), at: payment)
        shared.report(listed("Garden"), at: payment)
        await shared.sendPending()
        let first = try #require(database.batches.first)
        try #require(first.count == 2)
        database.failSave = false
        database.rejected = "Garden"
        await store().sendPending()
        #expect(database.batches.last?.map(\.recordID) == first.map(\.recordID))
        database.rejected = nil
        await store().sendPending()
        #expect(database.batches.last?.map(\.recordID) == [first[1].recordID])
        let reopened = store()
        let count = database.batches.count
        reopened.report(listed("CAFE BLUE"), at: payment)
        await reopened.sendPending()
        #expect(database.batches.count == count)
        reopened.report(listed("CAFE BLUE"), at: CLLocation(latitude: 22.302, longitude: 114.1))
        await reopened.sendPending()
        #expect(database.batches.count == count + 1)
    }

    @Test("Shared matches never replace existing rows, including a Google row with a kept name")
    func merge() async {
        let google = NearbyShop(name: "Another name", distance: 20, googlePlaceID: "id", source: .google,
                                keptName: "Café Blue")
        let shops = [listed("Ming Court (Mall)"), google]
        let additions = [listed("MING COURT"), listed("Cafe Blue"), listed("Book Nook"), listed("Book Nook - HK")]
        #expect(await SharedShops.merge(shops, shared: additions) == shops + [listed("Book Nook")])
    }

    @Test("Cached agreement survives reopening, rechecks 100 m and expires after three days")
    func cache() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        database.votes = [vote("a", latitude: 22.3008), vote("b", latitude: 22.3008)]
        #expect(await store().nearby(payment).count == 1)
        database.votes = []
        database.now.addTimeInterval(3 * 24 * 60 * 60 - 1)
        let reopened = store()
        #expect(await reopened.nearby(payment).count == 1)
        #expect(await reopened.nearby(CLLocation(latitude: 22.2996, longitude: 114.1)).isEmpty)
        #expect(database.queries == 1)
        database.now.addTimeInterval(1)
        #expect(await reopened.nearby(payment).isEmpty)
        #expect(await reopened.nearby(payment).isEmpty)
        #expect(database.queries == 2)
    }

    @Test("A failed or unresponsive query returns promptly and leaves the tile available for retry")
    func timeout() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let shared = store()
        database.votes = [vote("a"), vote("b")]
        database.failQuery = true
        #expect(await shared.nearby(payment).isEmpty)
        database.failQuery = false
        database.slow = true
        let start = ContinuousClock.now
        #expect(await shared.nearby(payment).isEmpty)
        // Exercise the production deadline, allowing for the test runner to
        // schedule the main actor after the timer fires.
        let elapsed = start.duration(to: .now)
        #expect(elapsed >= .seconds(3))
        #expect(elapsed < .seconds(4))
        database.slow = false
        #expect(await shared.nearby(payment).count == 1)
        #expect(database.queries == 3)
    }

    @Test("Only the newest 200 unsent picks and 1,000 sent keys remain")
    func reportLimits() async throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let shared = store()
        database.available = false
        for number in 0...200 {
            shared.report(listed("Shop \(number)"), at: payment)
            if number.isMultiple(of: 10) { await Task.yield() }
        }
        defaults.set((0..<1_000).map(String.init), forKey: "centre.sharedShops.sent")
        database.available = true
        await shared.sendPending()
        let batch = try #require(database.batches.first)
        #expect(batch.count == 200)
        #expect(batch.first?["name"] as? String == "Shop 1")
        #expect(batch.last?["name"] as? String == "Shop 200")
        let keys = try #require(defaults.stringArray(forKey: "centre.sharedShops.sent"))
        #expect(keys.count == 1_000)
        #expect(keys.first == "200")
        #expect(keys.last == "shop200:22.300,114.100")
    }

    @Test("The 201st cached tile evicts the first one")
    func tileLimit() async {
        defer { defaults.removePersistentDomain(forName: suite) }
        let shared = store()
        for index in 0...200 {
            _ = await shared.nearby(CLLocation(latitude: 22.3 + Double(index) / 1_000, longitude: 114.1))
        }
        _ = await shared.nearby(CLLocation(latitude: 22.301, longitude: 114.1))
        #expect(database.queries == 201)
        _ = await shared.nearby(payment)
        #expect(database.queries == 202)
    }
}
