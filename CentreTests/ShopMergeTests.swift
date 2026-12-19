import CoreLocation
import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("Keeping shop names")
@MainActor
struct ShopMergeTests {
    private let lat = 22.31835, lng = 114.16832

    private func google(_ name: String, _ distance: Double, category: String? = nil, dLat: Double = 0) -> NearbyShop {
        NearbyShop(name: name, distance: distance, googlePlaceID: "g-\(name)", source: .google,
                   latitude: lat + dLat, longitude: lng, category: category)
    }

    private func listed(_ name: String, _ distance: Double, other: [String] = [], category: String? = "Food",
                        dLat: Double = 0) -> ListedShop {
        ListedShop(name: name, otherNames: other, category: category,
                   latitude: lat + dLat, longitude: lng, distance: distance)
    }

    @Test("Same shop: branch notes ignored, malls not mistaken for shops")
    func sameShop() {
        #expect(MerchantNameMatcher.sameShop("Pizza Maru (Langham Place)", "Pizza Maru"))
        #expect(MerchantNameMatcher.sameShop("Ming Court Mong Kok", "Ming Court"))
        #expect(MerchantNameMatcher.sameShop("家嫂 (旺角)", "家嫂"))
        #expect(MerchantNameMatcher.sameShop("agnès b. CAFÉ & DÉLICES Langham Place", "Agnes B. Cafe"))
        #expect(MerchantNameMatcher.sameShop("Smokehouse Bar & Grill", "Smokehouse Bar and Grill"))
        #expect(!MerchantNameMatcher.sameShop("Langham Place", "Swatch Langham Place"))
        #expect(!MerchantNameMatcher.sameShop("Tea", "Steakhouse"))
        #expect(!MerchantNameMatcher.sameShop("POP MART (Langham Place)", "Swatch Langham Place"))
    }

    @Test("A Google shop keeps the list's name and category")
    func keptFromList() {
        let merged = NearbyShops.merge(
            google: [google("Ming Court Mong Kok", 10)], apple: [],
            listed: [listed("Ming Court", 12, category: "Food")]
        )
        #expect(merged.count == 1)
        #expect(merged[0].keptName == "Ming Court")
        #expect(merged[0].displayName == "Ming Court")
        #expect(merged[0].category == "Food")
    }

    @Test("A Chinese list name matches Google's English name through its other names")
    func otherNames() {
        let merged = NearbyShops.merge(
            google: [google("Honeymoon Dessert", 5)], apple: [],
            listed: [listed("滿記甜品", 6, other: ["Honeymoon Dessert"])]
        )
        #expect(merged.map(\.keptName) == ["滿記甜品"])
    }

    @Test("Google-only names aren't kept; brands keep Centre's name")
    func googleOnly() {
        let merged = NearbyShops.merge(
            google: [google("dokidoki", 5), google("Starbucks Coffee Langham Place", 8)], apple: [], listed: []
        )
        #expect(merged[0].keptName == nil)
        #expect(merged[0].displayName == "dokidoki")
        #expect(merged[1].keptName == "Starbucks")
    }

    @Test("Google places that aren't shops are left out")
    func notShops() {
        var college = google("Morningside College", 5)
        college.isShop = ShopCategory.isShop(type: "university")
        let merged = NearbyShops.merge(
            google: [college, google("Morningside Café", 8, category: "Food")], apple: [], listed: []
        )
        #expect(merged.map(\.name) == ["Morningside Café"])
        #expect(ShopCategory.isShop(type: "cafe"))
        #expect(!ShopCategory.isShop(type: "community_center"))
        #expect(ShopCategory.isShop(type: nil))
    }

    @Test("A same-named shop far away is not the same shop")
    func farApart() {
        let merged = NearbyShops.merge(
            google: [google("Cafe Plus", 5)], apple: [], listed: [listed("Cafe Plus", 9, dLat: 0.002)]
        )
        #expect(merged.first?.keptName == nil)
    }

    @Test("List-only shops are added only when Google's list looks cut short")
    func extras() {
        let sparse = NearbyShops.merge(google: [google("A Shop", 5)], apple: [],
                                       listed: [listed("Gone Cafe", 7)])
        #expect(sparse.map(\.name) == ["A Shop"])

        let many = (0..<NearbyShops.denseCount).map { google("Shop \($0)", Double($0 + 1)) }
        let dense = NearbyShops.merge(google: many, apple: [], listed: [listed("Bamboo Thai", 3.5)])
        #expect(dense.count == NearbyShops.denseCount + 1)
        #expect(dense.contains { $0.name == "Bamboo Thai" && $0.keptName == "Bamboo Thai" })
        // The listed café has a category, so it leads; the rest stay nearest first.
        #expect(dense.first?.name == "Bamboo Thai")
        #expect(dense.dropFirst().map(\.distance) == dense.dropFirst().map(\.distance).sorted())

        // Google sent a full list but the proxy dropped most of it as junk.
        let filtered = NearbyShops.merge(google: [google("A Shop", 5)], googleTotal: 20, apple: [],
                                         listed: [listed("Bamboo Thai", 7)])
        #expect(filtered.map(\.name).contains("Bamboo Thai"))
    }

    @Test("Without Google, Apple and the list are combined once each")
    func noGoogle() {
        let apple = NearbyShop(name: "Honeymoon Dessert", distance: 4, googlePlaceID: nil, source: .apple,
                               latitude: lat, longitude: lng)
        let merged = NearbyShops.merge(
            google: nil, apple: [apple],
            listed: [listed("Honeymoon Dessert", 5, category: "Food"), listed("Sony Store", 9, category: "Shopping")]
        )
        #expect(merged.map(\.name) == ["Honeymoon Dessert", "Sony Store"])
        #expect(merged[0].source == .apple)
        #expect(merged[0].category == "Food")
        #expect(merged.allSatisfy { $0.keptName != nil })
    }

    @Test("With the bundled list, Google's Langham Place shops get names Centre may keep")
    func bundled() {
        let here = CLLocationCoordinate2D(latitude: lat, longitude: lng)
        let list = NearbyShops.bundledList(near: here, radius: 60)
        #expect(list.count > 10)
        #expect(list.allSatisfy { $0.category != nil })
        let merged = NearbyShops.merge(
            google: [google("Honeymoon Dessert", 10), google("Sony Store Mong Kok", 20)], apple: [], listed: list
        )
        #expect(merged.allSatisfy { $0.keptName != nil })
    }

    @Test("Shop types map to Centre categories")
    func categories() {
        #expect(ShopCategory.centreCategory(for: "ramen_restaurant") == "Food")
        #expect(ShopCategory.centreCategory(for: "coffee_shop") == "Food")
        #expect(ShopCategory.centreCategory(for: "barber_shop") == "Other")
        #expect(ShopCategory.centreCategory(for: "supermarket") == "Groceries")
        #expect(ShopCategory.centreCategory(for: "pharmacy") == "Health")
        #expect(ShopCategory.centreCategory(for: "movie_theater") == "Entertainment")
        #expect(ShopCategory.centreCategory(for: "clothing_store") == "Shopping")
        #expect(ShopCategory.centreCategory(for: "MKPOICategoryCafe") == "Food")
        #expect(ShopCategory.centreCategory(for: "MKPOICategoryStore") == "Shopping")
        #expect(ShopCategory.centreCategory(for: nil) == nil)
    }

    private func octopus() throws -> (ModelContext, CentreExpense) {
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: CentreExpense.self, configurations: config))
        let expense = CentreExpense(amountInCents: 4200, merchant: "Octopus purchase", category: "Needs details",
                                    paymentMethod: "Octopus", date: .now)
        context.insert(expense)
        return (context, expense)
    }

    @Test("Picking a shop with a kept name saves it as shareable and sets the category")
    func pickKept() throws {
        let (_, expense) = try octopus()
        var shop = google("Ming Court Mong Kok", 10, category: "Food")
        shop.keptName = "Ming Court"
        PlaceFill.apply(shop, to: expense)
        #expect(ExpensePlaceAnnotation.place(in: expense.merchant) == "Ming Court")
        #expect(expense.googlePlaceID == nil)
        #expect(expense.category == "Food")
        #expect(!PlaceFill.hasGoogleName(expense))
        #expect(SplitPrefill(expense: expense).title.contains("Ming Court"))
    }

    @Test("Picking a Google-only shop keeps the name on this iPhone")
    func pickGoogleOnly() throws {
        let (_, expense) = try octopus()
        PlaceFill.apply(google("dokidoki", 5, category: "Shopping"), to: expense)
        #expect(ExpensePlaceAnnotation.place(in: expense.merchant) == "dokidoki")
        #expect(expense.googlePlaceID == "g-dokidoki")
        #expect(expense.category == "Shopping")
        #expect(PlaceFill.hasGoogleName(expense))
        #expect(!SplitPrefill(expense: expense).title.contains("dokidoki"))
    }
}
