import Foundation

/// Turns a Google place type or an Apple point-of-interest category into
/// one of Centre's categories, so picking a shop also fills its category.
nonisolated enum ShopCategory {
    private static let rules: [(category: String, words: [String])] = [
        // Before Food, so "barber_shop" isn't read as a bar.
        ("Other", ["barber", "hair", "nail", "salon", "spa", "laundry"]),
        ("Groceries", ["supermarket", "grocery", "convenience", "foodmarket", "food_store", "market",
                       "butcher", "liquor"]),
        ("Health", ["pharmacy", "drugstore", "doctor", "dentist", "dental", "clinic", "hospital",
                    "optician", "medical"]),
        ("Entertainment", ["movie", "cinema", "karaoke", "bowling", "amusement", "arcade", "gym",
                           "fitness", "night_club", "nightlife", "museum", "theater", "theatre",
                           "stadium", "musicvenue", "concert"]),
        ("Food", ["restaurant", "cafe", "coffee", "bakery", "bar", "pub", "food", "meal", "tea",
                  "dessert", "ice_cream", "juice", "sandwich", "deli", "bistro", "diner",
                  "confectionery", "donut", "bagel", "chocolate", "brewery", "winery", "eatery"]),
        ("Shopping", ["store", "shop", "mall", "boutique", "florist", "jewel"])
    ]

    private static let notShops = [
        "university", "school", "college", "community_center", "corporate_office", "government",
        "city_hall", "courthouse", "embassy", "church", "mosque", "temple", "place_of_worship",
        "apartment", "housing", "condominium", "non_profit", "association", "playground",
        "consultant", "lawyer", "accounting", "insurance", "real_estate", "employment", "library",
        "police", "fire_station", "post_office", "local_government", "hospital"
    ]

    /// Whether a Google place type can be a place someone paid at.
    static func isShop(type: String?) -> Bool {
        guard let key = type?.lowercased() else { return true }
        // "hospital" is not a shop, but a pharmacy inside one keeps its own type.
        return !notShops.contains { key.contains($0) }
    }

    /// `type` is a Google primary type ("ramen_restaurant") or an Apple
    /// category raw value ("MKPOICategoryCafe").
    static func centreCategory(for type: String?) -> String? {
        guard var key = type?.lowercased(), !key.isEmpty else { return nil }
        if key.hasPrefix("mkpoicategory") { key.removeFirst("mkpoicategory".count) }
        // Google's "market" types are food, but "supermarket" is caught first.
        return rules.first { rule in rule.words.contains { key.contains($0) } }?.category
    }
}
