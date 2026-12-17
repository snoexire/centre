import Testing
@testable import Centre

@Suite("Nearby merchant names")
struct MerchantNameMatcherTests {
    private func match(_ merchant: String, _ names: [String], abroad: Bool = false) -> String? {
        let shops = names.enumerated().map { index, name in
            NearbyShop(name: name, distance: Double(index + 1), googlePlaceID: nil, source: .apple)
        }
        return MerchantNameMatcher.match(merchant: merchant, among: shops, abroad: abroad)?.name
    }

    @Test("Brand variants and descriptors", arguments: [
        ("SBUX HK 1234", "Starbucks", false),
        ("MCDONALD'S (FESTIVAL WALK)", "McDonald’s", false),
        ("MCD 402", "McDonald’s", false),
        ("7-ELEVEN 1234", "7-Eleven", false),
        ("7-11", "Seven-Eleven", false),
        ("7-11 1234", "セブン-イレブン", true),
        ("LAWSON 12345", "ローソン", true),
        ("FAMILYMART SHINJUKU", "ファミリーマート", true),
        ("ユニクロ 新宿", "UNIQLO", true),
        ("MUJI STORE", "無印良品", true),
        ("PACIFIC COFFEE", "太平洋咖啡", false),
        ("MANNINGS", "萬寧", false),
        ("WATSONS", "屈臣氏", false),
        ("PARKnSHOP", "百佳", false),
        ("WELLCOME", "惠康", false),
        ("KPayHKG*TEA SHOP HOUSE 123 HK, Mong Kok", "Tea House", false),
        ("HONG KONG FISH CO & CHIPS LIMITED BRANCH", "Fish & Chips", false)
    ])
    func variants(merchant: String, name: String, abroad: Bool) {
        #expect(match(merchant, ["Local Bakery", name], abroad: abroad) == name)
    }

    @Test("Short names must be whole words, including after transliteration")
    func wholeWords() {
        #expect(match("TEA", ["Steakhouse"]) == nil)
        #expect(match("TEA", ["Steakhouse"], abroad: true) == nil)
        #expect(match("CAFE", ["Cafe East", "West Cafe"]) == nil)
        #expect(match("CAFE", ["North Café Corner"], abroad: true) != nil)
        #expect(match("TEA", ["Green Tea House"]) != nil)
        #expect(match("PEPPER LUNCH EXPRESS LANGHAM", ["Pepper Lunch Express (Langham Place)"]) != nil)
    }

    @Test("Joined names need at least six letters")
    func joinedNames() {
        #expect(match("PACIFIC COFFEE", ["PacificCoffee"]) != nil)
        #expect(match("SUN RAY", ["SunRay"]) != nil)
        #expect(match("SUN UP", ["SunUp"]) == nil)
    }

    @Test("A tie never falls back to the nearest shop")
    func ties() {
        #expect(match("UNIQLO", ["UNIQLO", "UNIQLO"]) == nil)
        #expect(match("CAFE", ["Cafe de Coral", "Starbucks Cafe"]) == nil)
        #expect(match("PAYPAL *ABC", ["Bookshop", "Coffee"]) == nil)
        #expect(match("SHOP 1234 HK", ["Shop & Save"]) == nil)
        #expect(match("7-11", ["Tea House", "7112"]) == nil)
    }

    @Test("Shared words cover at least 60% of the longer word set")
    func overlap() {
        #expect(match("Red Blue Green White Black", ["Blue Green Red Bakery Cafe"]) != nil)
        #expect(match("Red Blue Green White Black", ["Blue Red Bakery Cafe"]) == nil)
    }

    @Test("Only abroad, also try Latin script, accents and five-letter prefixes")
    func abroad() {
        #expect(match("TOKYO", ["トウキョウ"]) == nil)
        #expect(match("SAKURA", ["さくら"], abroad: true) != nil)
        #expect(match("CAFE", ["Café"], abroad: true) != nil)
        #expect(match("AKIHABARA", ["Akihane"]) == nil)
        #expect(match("AKIHABARA", ["Akihane"], abroad: true) != nil)
        #expect(match("AKIHABARA", ["Akihone"], abroad: true) == nil)
        #expect(match("AKIHABARA", ["Akihane", "Akihama"], abroad: true) == nil)
    }
}
