import CoreLocation
import Foundation
import MapKit
import Testing
@testable import Centre

@MainActor
@Suite("Nearby shops")
struct NearbyShopsTests {
    private let location = CLLocation(latitude: 22.3, longitude: 114.1)

    @Test("Clamp accuracy, reject unusable fixes and stop after ten in range")
    func radius() async {
        var radii: [Double] = []
        let service = NearbyShops(proxy: { _, radius in
            radii.append(radius)
            return ((1...15).reversed().map {
                NearbyShop(name: "Shop", distance: Double($0), googlePlaceID: String($0), source: .google)
            }, true)
        }, apple: { _, _, _ in Issue.record("Google answered"); return [] })
        for accuracy in [10.0, 60, 100] {
            let result = await service.shops(near: location, accuracy: accuracy, useGoogle: true)
            #expect(result.shops.map(\.distance) == (1...10).map(Double.init))
            #expect(result.online)
        }
        for accuracy in [150.0, -1, .infinity, .nan] {
            let result = await service.shops(near: location, accuracy: accuracy, useGoogle: true)
            #expect(result.shops.isEmpty)
        }
        #expect(radii == [25, 60, 100])
    }

    @Test("A nil list uses Apple and filters distant shops")
    func apple() async {
        let service = NearbyShops(proxy: { _, _ in (nil, true) }, apple: { _, radius, limit in
            #expect(radius == 25)
            #expect(limit == 10)
            return [30, 15, 10].map { NearbyShop(name: "Shop", distance: $0, googlePlaceID: nil, source: .apple) }
        })
        let answer = await service.shops(near: location, accuracy: 10, useGoogle: true)
        #expect(answer.shops.map(\.distance) == [10, 15])
        #expect(answer.online)
        #expect(answer.shops.first?.source == .apple)
    }

    @Test("An empty Google list is an answer")
    func empty() async {
        let service = NearbyShops(proxy: { _, _ in ([], true) },
                                  apple: { _, _, _ in Issue.record("Unnecessary fallback"); return [] })
        let result = await service.shops(near: location, accuracy: 25, useGoogle: true)
        #expect(result.shops.isEmpty)
        #expect(result.online)
    }

    @Test("Only network failures leave the lookup waiting")
    func offline() async {
        let failed = NearbyShops(proxy: { _, _ in (nil, false) },
                                 apple: { _, _, _ in throw URLError(.notConnectedToInternet) })
        let missing = NearbyShops(proxy: { _, _ in (nil, false) },
                                  apple: { _, _, _ in throw MKError(.placemarkNotFound) })
        let offline = await failed.shops(near: location, accuracy: 30, useGoogle: true)
        let none = await missing.shops(near: location, accuracy: 30, useGoogle: true)
        #expect(!offline.online)
        #expect(none.online)
        #expect(NearbyShops.networkFailure(CLError(.network)))
    }

    @Test("Five shops within 15 metres of the nearest distance get six chips")
    func chipCount() {
        func count(_ distances: [Double]) -> Int {
            NearbyShops.chipCount(for: distances.map {
                NearbyShop(name: "Shop", distance: $0, googlePlaceID: nil, source: .apple)
            })
        }
        #expect(count([]) == 3)
        #expect(count([10, 11, 12, 13]) == 3)
        #expect(count([10, 11, 12, 13, 25.1, 32]) == 3)
        #expect(count([25, 10, 11, 12, 13, 32]) == 6)
    }

    private var fix: CLLocation {
        CLLocation(coordinate: location.coordinate, altitude: 0, horizontalAccuracy: 8,
                   verticalAccuracy: -1, timestamp: .now)
    }

    @Test("A throttled Apple search is retried, not cached as no shops")
    func throttledSearch() async {
        var calls = 0
        let service = NearbyShops(proxy: { _, _ in (nil, true) }, apple: { _, _, _ in
            calls += 1
            if calls == 1 { throw MKError(.loadingThrottled) }
            return [NearbyShop(name: "Bakery", distance: 10, googlePlaceID: nil, source: .apple)]
        })
        let first = await service.shops(for: "payment", near: fix, useGoogle: false)
        #expect(!first.online)
        let retry = await service.shops(for: "payment", near: fix, useGoogle: false)
        #expect(retry.online)
        #expect(retry.shops.first?.name == "Bakery")
        #expect(calls == 2)
    }

    @Test("A detail lookup retries after losing the network")
    func detailFailure() async {
        var calls = 0
        let service = NearbyShops(proxy: { _, _ in
            calls += 1
            return (nil, false)
        }, apple: { _, _, _ in
            if calls == 1 { throw URLError(.notConnectedToInternet) }
            return [NearbyShop(name: "Bakery", distance: 10, googlePlaceID: nil, source: .apple)]
        })
        let offline = await service.shops(for: "payment", near: fix, useGoogle: true)
        #expect(!offline.online)
        let retry = await service.shops(for: "payment", near: fix, useGoogle: true)
        #expect(retry.online)
        #expect(retry.shops.first?.name == "Bakery")
        #expect(calls == 2)
    }

    @Test("An Apple-only answer cannot mask a Google lookup for the same payment")
    func separateCaches() async {
        var googleCalls = 0
        var appleCalls = 0
        let service = NearbyShops(proxy: { _, _ in
            googleCalls += 1
            return ([NearbyShop(name: "Bakery", distance: 10, googlePlaceID: "id", source: .google)], true)
        }, apple: { _, _, _ in
            appleCalls += 1
            return [NearbyShop(name: "Cafe", distance: 10, googlePlaceID: nil, source: .apple)]
        })
        for _ in 0..<2 {
            let apple = await service.shops(for: "same", near: fix, useGoogle: false)
            let google = await service.shops(for: "same", near: fix, useGoogle: true)
            #expect(apple.shops.first?.source == .apple)
            #expect(google.shops.first?.source == .google)
        }
        #expect(appleCalls == 1)
        #expect(googleCalls == 1)
    }

    @Test("Concurrent detail requests share an answer for the session")
    func reuse() async {
        var calls = 0
        let service = NearbyShops(proxy: { _, _ in
            calls += 1
            await Task.yield()
            return ([NearbyShop(name: "Bakery", distance: 10, googlePlaceID: "id", source: .google)], true)
        })
        let fix = self.fix
        async let matching = service.shops(for: "same", near: fix, useGoogle: true)
        async let opening = service.shops(for: "same", near: fix, useGoogle: true)
        let (first, second) = await (matching, opening)
        let reopened = await service.shops(for: "same", near: fix, useGoogle: true)
        #expect(first.shops == second.shops)
        #expect(reopened.shops.first?.name == "Bakery")
        #expect(calls == 1)
    }
}
