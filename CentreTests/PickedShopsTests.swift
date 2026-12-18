import CoreLocation
import Foundation
import Testing
@testable import Centre

@MainActor
@Suite("Picked shops")
struct PickedShopsTests {
    private let payment = CLLocation(latitude: 22.3, longitude: 114.1)
    private let defaults = UserDefaults(suiteName: "PickedShopsTests.\(UUID().uuidString)")!

    private func withStore(_ test: (PickedShops) throws -> Void) rethrows {
        defer { defaults.removeObject(forKey: "centre.pickedShops") }
        try test(PickedShops(defaults: defaults))
    }

    private func north(_ metres: Double) -> CLLocation {
        CLLocation(latitude: payment.coordinate.latitude + metres / 110_735, longitude: payment.coordinate.longitude)
    }

    private func listed(_ name: String, _ distance: Double = 0, category: String? = nil) -> NearbyShop {
        NearbyShop(name: name, distance: distance, googlePlaceID: nil, source: .listed,
                   category: category, keptName: name)
    }

    @Test("Picks survive reopening and rank by count, then recency, before category and distance")
    func order() {
        withStore { store in
            let favourite = listed("Ming Court", 75)
            let older = listed("Flower House", 10)
            let recent = listed("South Pier", 60)
            let near = listed("Bakery", 5, category: "Food")
            let far = listed("Grocery", 40, category: "Shopping")
            let other = listed("Corner", 1)
            let shops = [other, far, older, favourite, recent, near]
            #expect(store.order(shops, near: payment) == [near, far, other, older, recent, favourite])
            store.record(favourite, at: payment)
            store.record(listed("MING COURT (Mall)"), at: north(5))
            store.record(older, at: payment)
            store.record(recent, at: payment)

            let reopened = PickedShops(defaults: defaults)
            #expect(reopened.order(shops, near: north(10)) == [favourite, recent, older, near, far, other])
        }
    }

    @Test("Google-only picks store just the ID and need a live match, even if the name changes")
    func googleOnly() throws {
        try withStore { store in
            var google = NearbyShop(name: "Private listing", distance: 50, googlePlaceID: "place-123",
                                    source: .google, latitude: 22.30041, longitude: 114.10035)
            store.record(google, at: payment)
            let data = try #require(defaults.data(forKey: "centre.pickedShops"))
            let json = String(decoding: data, as: UTF8.self)
            #expect(json.contains("place-123"))
            #expect(!json.contains("Private listing"))
            #expect(!json.contains("22.30041"))
            #expect(!json.contains("114.10035"))
            let other = listed("Private listing", 4, category: "Food")
            #expect(store.order([], near: payment).isEmpty)
            #expect(store.order([other], near: payment) == [other])
            google = NearbyShop(name: "Renamed", distance: 70, googlePlaceID: "place-123", source: .google)
            #expect(store.order([other, google], near: payment) == [google, other])
        }
    }

    @Test("An exact Google ID takes precedence over a more recently picked namesake")
    func exactID() {
        withStore { store in
            let branch = NearbyShop(name: "Pine (East)", distance: 15, googlePlaceID: "east", source: .google)
            let other = listed("Pine (West)")
            store.record(branch, at: payment)
            store.record(other, at: payment)
            store.record(branch, at: payment)
            #expect(store.order([], near: payment) == [other])
            #expect(store.order([branch], near: payment) == [branch])
        }
    }

    @Test("A Google row lacking both an ID and a keepable name cannot be recorded")
    func noID() {
        withStore { store in
            store.record(NearbyShop(name: "Private", distance: 1, googlePlaceID: nil, source: .google), at: payment)
            #expect(defaults.data(forKey: "centre.pickedShops") == nil)
        }
    }

    @Test("A Google row with a keepable name saves that name without Google's ID or coordinates")
    func keptName() throws {
        try withStore { store in
            let google = NearbyShop(name: "Private listing", distance: 35, googlePlaceID: "place-123",
                                    source: .google, latitude: 22.30041, longitude: 114.10035, keptName: "Café Blue")
            store.record(google, at: payment)
            let data = try #require(defaults.data(forKey: "centre.pickedShops"))
            let json = String(decoding: data, as: UTF8.self)
            #expect(!json.contains("Private listing"))
            #expect(!json.contains("place-123"))
            #expect(!json.contains("22.30041"))
            #expect(!json.contains("114.10035"))
            #expect(store.order([], near: payment) == [listed("Café Blue")])

            let live = NearbyShop(name: "Another listing", distance: 45, googlePlaceID: "new-id",
                                  source: .google, keptName: "Cafe Blue (Central)")
            let other = listed("Closer", 2, category: "Food")
            #expect(store.order([other, live], near: payment) == [live, other])
        }
    }

    @Test("A missing Apple shop uses its own coordinates and a typed shop uses the payment spot")
    func missingShops() {
        withStore { store in
            let point = north(50)
            let apple = NearbyShop(name: "Book Nook", distance: 50, googlePlaceID: nil, source: .apple,
                                   latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
            store.record(apple, at: payment)
            store.record(listed("Lucky Noodles"), at: payment)
            let next = north(12)
            var bookshop = listed("Book Nook", next.distance(from: point))
            bookshop.latitude = point.coordinate.latitude
            bookshop.longitude = point.coordinate.longitude
            let typed = listed("Lucky Noodles", next.distance(from: payment))
            #expect(store.order([], near: next) == [typed, bookshop])
        }
    }

    @Test("The nearest payment spot must be within 25 metres")
    func radius() {
        withStore { store in
            let inside = north(24.9)
            let outside = north(25.1)
            #expect(inside.distance(from: payment) < 25)
            #expect(outside.distance(from: payment) > 25)
            store.record(listed("First"), at: payment)
            #expect(store.order([], near: inside).first?.displayName == "First")
            #expect(store.order([], near: outside).isEmpty)
            store.record(listed("Second"), at: outside)
            #expect(store.order([], near: inside).map(\.displayName) == ["Second"])
            #expect(store.order([], near: payment).map(\.displayName) == ["First"])
        }
    }

    @Test("The five most recently picked shops remain at a spot")
    func pickLimit() {
        withStore { store in
            for name in ["Oak", "Pine", "Willow", "Elm", "Birch", "Oak", "Cedar"] {
                store.record(listed(name), at: payment)
            }
            #expect(store.order([], near: payment).map(\.displayName) == ["Oak", "Cedar", "Birch", "Elm", "Willow"])
        }
    }

    @Test("Only the 300 most recently used spots remain")
    func spotLimit() {
        withStore { store in
            let shop = listed("Bakery")
            for index in 0..<300 {
                store.record(shop, at: north(Double(index) * 50))
            }
            store.record(shop, at: payment)
            store.record(shop, at: north(15_000))
            #expect(store.order([], near: payment) == [shop])
            #expect(store.order([], near: north(50)).isEmpty)
            #expect(store.order([], near: north(100)) == [shop])
            #expect(store.order([], near: north(15_000)) == [shop])
        }
    }
}
