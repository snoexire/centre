import CoreLocation
import Foundation
import MapKit
import SwiftData
import Testing
@testable import Centre

@Suite("Filling nearby places")
@MainActor
struct PlaceFillTests {
    private let google = NearbyShop(name: "ローソン", distance: 12, googlePlaceID: "jp-lawson", source: .google)
    private let apple = NearbyShop(name: "ローソン", distance: 12, googlePlaceID: nil, source: .apple)
    private let noProxy: NearbyShops.Proxy = { _, _ in
        Issue.record("Automatic fill contacted the proxy")
        return (nil, false, nil)
    }

    private func context() throws -> ModelContext {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: CentreExpense.self, configurations: config))
    }

    @discardableResult
    private func insert(_ merchant: String, in context: ModelContext, date: Date = .now) -> CentreExpense {
        let expense = CentreExpense(amountInCents: 3500, merchant: merchant, category: "Needs details",
                                    paymentMethod: "Credit card", date: date)
        expense.latitude = 35.68
        expense.longitude = 139.76
        expense.locationAccuracy = 15
        context.insert(expense)
        return expense
    }

    @Test("An Apple match, timestamp, country and area persist, preserving the merchant")
    func match() async throws {
        let context = try context()
        let expense = insert("LAWSON 12345", in: context)
        try context.save()
        var calls = 0
        let service = NearbyShops(proxy: noProxy, apple: { _, _, _ in
            calls += 1
            return [apple]
        })
        await PlaceFill.fillWaiting(in: context, nearby: service) { fix in
            #expect(fix.coordinate.latitude == 35.68 && fix.coordinate.longitude == 139.76)
            return ("Tokyo", "JP")
        }
        #expect(ExpensePlaceAnnotation.merchant(in: expense.merchant) == "LAWSON 12345")
        #expect(ExpensePlaceAnnotation.place(in: expense.merchant) == "ローソン")
        #expect(expense.googlePlaceID == nil)
        #expect(expense.countryCode == "JP")
        #expect(expense.areaName == "Tokyo")
        #expect(expense.placeLookupAt != nil)
        let fresh = ModelContext(context.container)
        let saved = try #require(try fresh.fetch(FetchDescriptor<CentreExpense>()).first)
        #expect(saved.merchant == expense.merchant)
        #expect(saved.placeLookupAt == expense.placeLookupAt)
        #expect(calls == 1)
    }

    @Test("Card and screen payments use Apple only and save the bank descriptor's brand")
    func appleOnly() async throws {
        let context = try context()
        let expenses = ["Credit card", "AlipayHK", "WeChat Pay"].map { method in
            let expense = insert("STARBUCKS COFFEE", in: context)
            expense.paymentMethod = method
            return expense
        }
        let duplicate = insert("Blue-BIRD!", in: context)
        try context.save()
        var proxyCalls = 0
        var appleCalls = 0
        let service = NearbyShops(proxy: { _, _ in
            proxyCalls += 1
            return (nil, true, nil)
        }, apple: { _, _, _ in
            appleCalls += 1
            return [
                NearbyShop(name: "Starbucks New Town Plaza", distance: 5, googlePlaceID: nil, source: .apple),
                NearbyShop(name: "Blue Bird", distance: 8, googlePlaceID: nil, source: .apple)
            ]
        })
        await PlaceFill.fillWaiting(in: context, nearby: service) { _ in ("Sha Tin", "HK") }
        #expect(proxyCalls == 0)
        #expect(appleCalls == 4)
        for expense in expenses {
            #expect(ExpensePlaceAnnotation.place(in: expense.merchant) == "Starbucks")
            #expect(expense.googlePlaceID == nil)
        }
        #expect(duplicate.merchant == "Blue-BIRD!")
        #expect(duplicate.placeLookupAt != nil)
        #expect(duplicate.googlePlaceID == nil)
    }

    @Test("Chip selection stores the Centre brand, place ID and timestamp")
    func pickedBrand() throws {
        let context = try context()
        let expense = insert("Octopus purchase", in: context)
        expense.paymentMethod = "Octopus"
        let shop = NearbyShop(name: "Pepper Lunch Express (Langham Place)", distance: 3,
                              googlePlaceID: "pepper", source: .google)
        PlaceFill.apply(shop, to: expense)
        #expect(ExpensePlaceAnnotation.place(in: expense.merchant) == "Pepper Lunch")
        #expect(expense.googlePlaceID == "pepper")
        #expect(expense.placeLookupAt != nil)
        #expect(!PlaceFill.hasGoogleName(expense))
    }

    @Test("No requests for excluded, imprecise, already answered or already placed payments")
    func skips() async throws {
        let context = try context()
        insert("Keeta", in: context)
        insert("MTR", in: context).paymentMethod = "Octopus"
        insert("Octopus", in: context).category = "Top-up"
        insert("Old", in: context).placeLookupAt = .now
        insert("Shop · Place: My place", in: context)
        insert("Too vague", in: context).locationAccuracy = 101
        insert("Invalid", in: context).latitude = -100
        insert("Missing", in: context).latitude = nil
        let campus = insert("Campus", in: context)
        let pin = try #require(CentrePlaceCatalog.bundledPlaces.first)
        campus.latitude = pin.latitude
        campus.longitude = pin.longitude
        try context.save()
        let service = NearbyShops(proxy: noProxy, apple: { _, _, _ in
            Issue.record("Unexpected shop lookup")
            return []
        })
        await PlaceFill.fillWaiting(in: context, nearby: service) { _ in
            Issue.record("Unexpected reverse geocode")
            return (nil, nil)
        }
    }

    @Test("No signal leaves the payment waiting, then a new pass fills it")
    func retry() async throws {
        let context = try context()
        let expense = insert("LAWSON", in: context)
        expense.areaName = "Shinjuku"
        try context.save()
        var calls = 0
        let service = NearbyShops(proxy: noProxy, apple: { _, _, _ in
            calls += 1
            if calls == 1 { throw URLError(.notConnectedToInternet) }
            return [apple]
        })
        await PlaceFill.fillWaiting(in: context, nearby: service) { _ in throw CLError(.network) }
        #expect(calls == 0)
        #expect(expense.placeLookupAt == nil)
        await PlaceFill.fillWaiting(in: context, nearby: service) { _ in ("Tokyo", "JP") }
        #expect(expense.placeLookupAt == nil)
        #expect(expense.googlePlaceID == nil)
        await PlaceFill.fillWaiting(in: context, nearby: service) { _ in ("Tokyo", "JP") }
        #expect(expense.placeLookupAt != nil)
        #expect(ExpensePlaceAnnotation.place(in: expense.merchant) == "ローソン")
        #expect(expense.googlePlaceID == nil)
        #expect(expense.areaName == "Shinjuku")
        #expect(calls == 2)
    }

    @Test("A throttled geocoder waits, but a definite no-address answer still allows shops")
    func geocodingErrors() async throws {
        let context = try context()
        let expense = insert("LAWSON", in: context)
        try context.save()
        let service = NearbyShops(proxy: noProxy, apple: { _, _, _ in [apple] })
        await PlaceFill.fillWaiting(in: context, nearby: service) { _ in throw MKError(.loadingThrottled) }
        #expect(expense.placeLookupAt == nil)
        await PlaceFill.fillWaiting(in: context, nearby: service) { _ in throw MKError(.placemarkNotFound) }
        #expect(expense.placeLookupAt != nil)
        #expect(ExpensePlaceAnnotation.place(in: expense.merchant) == "ローソン")
        #expect(expense.googlePlaceID == nil)
    }

    @Test("An Octopus purchase only fetches shops on opening, and an empty match is final")
    func unnamed() async throws {
        let context = try context()
        let octopus = insert("Octopus purchase", in: context)
        octopus.paymentMethod = "Octopus"
        let unmatched = insert("Unrelated", in: context)
        try context.save()
        var calls = 0
        var geocodes = 0
        let service = NearbyShops(proxy: { _, _ in
            calls += 1
            return ([google], true, nil)
        }, apple: { _, _, _ in
            calls += 1
            return [apple]
        })
        for _ in 0..<2 {
            await PlaceFill.fillWaiting(in: context, nearby: service) { _ in
                geocodes += 1
                return ("Tokyo", "JP")
            }
        }
        #expect(geocodes == 2)
        #expect(calls == 1)
        #expect(octopus.placeLookupAt != nil)
        #expect(unmatched.placeLookupAt != nil)
        #expect(unmatched.googlePlaceID == nil)
        #expect(unmatched.merchant == "Unrelated")
        let location = try #require(PlaceFill.location(for: octopus))
        let answer = await service.shops(for: octopus.notificationID, near: location, useGoogle: true)
        // Google, then Apple for a name Centre may keep.
        #expect(calls == 3)
        let shop = try #require(answer.shops.first)
        #expect(shop.source == .google)
        #expect(shop.keptName == "ローソン")
        PlaceFill.apply(shop, to: octopus)
        #expect(octopus.googlePlaceID == nil)
        #expect(!PlaceFill.hasGoogleName(octopus))
        #expect(ExpenseRow.title(for: octopus) == "ローソン")
        #expect(PlaceFill.location(for: octopus) == nil)
    }

    @Test("The ten newest eligible payments run first, even with newer ineligible rows")
    func limit() async throws {
        let context = try context()
        let expenses = (0..<13).map {
            insert("Market", in: context, date: Date(timeIntervalSince1970: Double($0)))
        }
        insert("MTR", in: context)
        try context.save()
        var calls = 0
        let service = NearbyShops(proxy: noProxy, apple: { _, _, _ in
            calls += 1
            return []
        })
        await PlaceFill.fillWaiting(in: context, nearby: service) { _ in (nil, "HK") }
        #expect(calls == 10)
        #expect(expenses.prefix(3).allSatisfy { $0.placeLookupAt == nil })
        #expect(expenses.suffix(10).allSatisfy { $0.placeLookupAt != nil })
    }

    @Test("Editing other fields preserves the ID, replacing the place clears it")
    func editPlace() throws {
        let fixture = try RepositoryFixture()
        PlaceFill.apply(google, to: fixture.expense)
        try fixture.appContext.save()
        let repository = LocalExpenseEditingRepository(container: fixture.container)
        var draft = try #require(try repository.loadExpense(id: fixture.expense.notificationID))
        draft.category = "Groceries"
        try repository.updateExpense(draft)
        let first = try ModelContext(fixture.container).fetch(FetchDescriptor<CentreExpense>())
        #expect(first.first?.googlePlaceID == "jp-lawson")
        draft.merchant = ExpensePlaceAnnotation.applying(place: "My shop", preserving: draft.merchant)
        try repository.updateExpense(draft)
        let second = try ModelContext(fixture.container).fetch(FetchDescriptor<CentreExpense>())
        #expect(second.first?.googlePlaceID == nil)
    }

    @Test("Overlapping launches don't geocode or look up the same payment twice")
    func concurrentFills() async throws {
        let context = try context()
        insert("LAWSON", in: context)
        try context.save()
        var calls = 0
        var geocodes = 0
        let service = NearbyShops(proxy: noProxy, apple: { _, _, _ in
            calls += 1
            return [apple]
        })
        let geocode: PlaceFill.Geocode = { _ in
            geocodes += 1
            await Task.yield()
            return ("Tokyo", "JP")
        }
        async let first: Void = PlaceFill.fillWaiting(in: context, nearby: service, geocode: geocode)
        async let second: Void = PlaceFill.fillWaiting(in: context, nearby: service, geocode: geocode)
        _ = await (first, second)
        #expect(calls == 1)
        #expect(geocodes == 1)
    }

    @Test("A late result cannot overwrite a manual choice")
    func editedWhileWaiting() async throws {
        let context = try context()
        let expense = insert("LAWSON", in: context)
        try context.save()
        let service = NearbyShops(proxy: noProxy, apple: { _, _, _ in
            expense.merchant = ExpensePlaceAnnotation.applying(place: "My pick", preserving: expense.merchant)
            return [apple]
        })
        await PlaceFill.fillWaiting(in: context, nearby: service) { _ in ("Tokyo", "JP") }
        #expect(ExpensePlaceAnnotation.place(in: expense.merchant) == "My pick")
        #expect(expense.googlePlaceID == nil)
    }
}
