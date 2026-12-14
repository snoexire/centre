import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("Hong Kong card brands", .serialized)
@MainActor
struct BrandMerchantsTests {
    @Test("Card descriptors become clean names and categories", arguments: [
        ("MCDONALD'S #123", "McDonald's", "Food"),
        ("MCD 0451", "McDonald's", "Food"),
        ("KFC-HK MONGKOK", "KFC", "Food"),
        ("STARBUCKS COFFEE 123", "Starbucks", "Food"),
        ("APPLE.COM/BILL", "Apple Services", "Entertainment"),
        ("APPLE SERVICES", "Apple Services", "Entertainment"),
        ("APPLE STORE IFC", "Apple Store", "Shopping"),
        ("APPLE HONG KONG", "Apple Store", "Shopping"),
        ("APPLE ONLINE STORE", "Apple Store", "Shopping"),
        ("NETFLIX.COM", "Netflix", "Entertainment"),
        ("SPOTIFY P1234", "Spotify", "Entertainment"),
        ("STEAMGAMES.COM", "Steam Games", "Entertainment"),
        ("H&M HK", "H&M", "Shopping"),
        ("H & M HK", "H&M", "Shopping"),
        ("UNIQLO HYSAN", "Uniqlo", "Shopping"),
        ("UNIQLO", "Uniqlo", "Shopping"),
        ("譚仔三哥米線(旺角)", "TamJai SamGor", "Food"),
        ("7-ELEVEN 1234", "7-Eleven", "Groceries"),
        ("WATSONS 0123", "Watsons", "Health"),
        ("KPay*McDonald’s, Mong Kok", "McDonald's", "Food"),
        ("7 ‑ ELEVEN", "7-Eleven", "Groceries"),
        ("kfcx—kfc", "KFC", "Food"),
        ("%  Arabica IFC", "% Arabica", "Food"),
        ("SUBWAY SANDWICH 123", "Subway", "Food"),
        ("SHELL SERVICE STATION", "Shell", "Transport"),
        ("BROADWAY PHOTO SUPPLY", "Broadway", "Shopping"),
        ("BROADWAY CINEMA", "Broadway Circuit", "Entertainment"),
        ("CLP POWER HK", "CLP", "Bills")
    ])
    func recognized(_ example: (text: String, name: String, category: String)) throws {
        try withEmptyLearning {
            let result = try #require(CampusMerchantAliases.autoClassification(for: example.text))
            #expect(result.merchant == example.name)
            #expect(result.category == example.category)
        }
    }

    @Test("Common words, partial names and transit fares stay unmatched", arguments: [
        "APPLE DAILY", "PINEAPPLE BUN SHOP", "SHELLFISH KING", "THE GAP YEAR",
        "SUBWAY STATION KIOSK", "MCDONNELL TRADING", "KFCX", "HAMMER STORE",
        "Octopus purchase", "MTR", "MTR FARE", "MTR SHOPS", "NEXT STOP", "COACH TICKET",
        "STEAM ROOM", "FUSION RESTAURANT", "SHELL", "APPLE", "BROADWAY", "FORTRESS", "NEW BALANCE HK$10",
        "KFC123", "7MCD", "中KFC", "H&Mé", "SHOP%ARABICA", "APPLE.COM/BILLING"
    ])
    func unrecognized(_ text: String) {
        #expect(BrandMerchants.match(for: text) == nil)
    }

    @Test("The longest whole keyword wins across the entire descriptor")
    func longestKeyword() {
        #expect(BrandMerchants.match(for: "TAMJAI SAMGOR 123")?.name == "TamJai SamGor")
        #expect(BrandMerchants.match(for: "UBER *EATS HK")?.name == "Uber Eats")
        #expect(BrandMerchants.match(for: "KFC / APPLE STORE IFC")?.name == "Apple Store")
        #expect(BrandMerchants.match(for: "APPLE STORE IFC / KFC")?.name == "Apple Store")
    }

    @Test("Campus rules take priority even over an online brand")
    func campusWins() throws {
        for text in ["SOCIAL CORNER", "SOCIAL CORNER *NETFLIX.COM"] {
            let result = try #require(CampusMerchantAliases.autoClassification(for: text))
            #expect(ExpensePlaceAnnotation.merchant(in: result.merchant) == "Social Corner")
            #expect(ExpensePlaceAnnotation.group(in: result.merchant) == .mc)
            #expect(result.category == "Food")
            #expect(!CampusMerchantAliases.isOnline(merchant: text))
        }
    }

    @Test("Three answers override the brand and restore the physical location")
    func learnedNameWins() throws {
        try withEmptyLearning {
            let text = "SPOTIFY CAMPUS CAFE"
            for _ in 1...3 {
                #expect(CampusMerchantAliases.autoClassification(for: text)?.merchant == "Spotify")
                LearnedPlaces.rememberMerchant(merchant: text, group: .na, service: .cafe)
            }
            let result = try #require(CampusMerchantAliases.autoClassification(for: text))
            #expect(ExpensePlaceAnnotation.group(in: result.merchant) == .na)
            #expect(result.category == "Food")
            #expect(!CampusMerchantAliases.isOnline(merchant: text))
            let expense = try record(text, approved: true)
            #expect(expense.merchant == result.merchant)
            #expect(expense.latitude == 22.3193)
        }
    }

    @Test("Only shop payments keep a location, immediately or after card approval",
          arguments: [true, false])
    func recording(approved: Bool) throws {
        try withEmptyLearning {
            let shop = try record("APPLE ONLINE STORE", approved: approved)
            #expect(shop.merchant == "Apple Store")
            #expect(shop.category == "Shopping")
            #expect(ExpensePlaceAnnotation.place(in: shop.merchant) == nil)
            #expect(!CampusMerchantAliases.isOnline(merchant: shop.merchant))
            #expect(shop.latitude == 22.3193)
            #expect(shop.longitude == 114.1694)
            #expect(shop.locationAccuracy == 12)
            #expect(shop.locationCapturedAt != nil)

            let online = try record("APPLE.COM/BILL", approved: approved)
            #expect(online.merchant == "Apple Services")
            #expect(online.category == "Entertainment")
            #expect(ExpensePlaceAnnotation.place(in: online.merchant) == nil)
            #expect(CampusMerchantAliases.isOnline(merchant: online.merchant))
            #expect(online.latitude == nil)
            #expect(online.longitude == nil)
            #expect(online.locationAccuracy == nil)
            #expect(online.locationCapturedAt == nil)
            #expect(LearnedPlaces.unsentMerchants.isEmpty)
            #expect(LearnedPlaces.unsentVendingMachines.isEmpty)
        }
    }

    @Test("Distinct brands have valid categories, unique keywords and reviewed abbreviations")
    func catalog() {
        var names: Set<String> = []
        var keywords: Set<String> = []
        var shortKeywords: Set<String> = []
        for brand in BrandMerchants.brands {
            #expect(!brand.name.isEmpty)
            #expect(names.insert(brand.name).inserted)
            #expect(CentreOptions.categories.contains(brand.category))
            #expect(!brand.keywords.isEmpty)
            for variant in brand.keywords {
                let keyword = BrandMerchants.normalized(variant)
                #expect(!keyword.isEmpty)
                #expect(keywords.insert(keyword).inserted, "Duplicate keyword \(keyword)")
                if keyword.filter({ $0.isLetter || $0.isNumber }).count <= 3 {
                    shortKeywords.insert(keyword)
                }
                #expect(BrandMerchants.match(for: variant)?.name == brand.name, "\(variant)")
            }
        }
        #expect(names.count >= 150)
        #expect(shortKeywords == BrandMerchants.allowedShortKeywords)
    }

    @Test("A saved name retains the brand's location policy when reopened")
    func savedNames() {
        withEmptyLearning {
            for brand in BrandMerchants.brands {
                let online = CampusMerchantAliases.isOnline(merchant: brand.name)
                #expect(online == (brand.kind == .online), "\(brand.name)")
            }
        }
    }

    // MARK: - Helpers

    private func withEmptyLearning(_ test: () throws -> Void) rethrows {
        let previous = LearnedPlaces.defaults
        LearnedPlaces.defaults = UserDefaults(suiteName: "BrandMerchantsTests")!
        LearnedPlaces.forgetAll()
        defer {
            LearnedPlaces.forgetAll()
            LearnedPlaces.defaults = previous
        }
        try test()
    }

    private func record(_ text: String, approved: Bool) throws -> CentreExpense {
        let container = try ModelContainer(
            for: CentreExpense.self, PaymentImportEvent.self, PaymentSourceSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        let source = PaymentSourceSettings(
            notificationLabel: "Test Bank", paymentType: "Credit card", recordingEnabled: approved
        )
        source.hasEverEnabledRecording = approved
        source.discoveryNotificationAttempted = true
        context.insert(source)
        try context.save()

        let notifications = PaymentImportService.notifiesPayments
        PaymentImportService.notifiesPayments = false
        defer { PaymentImportService.notifiesPayments = notifications }
        _ = try PaymentImportService.record(
            title: source.notificationLabel, subtitle: text, body: "HK$45.00",
            date: Date(timeIntervalSince1970: 1_700_000_000), source: "synthetic-test",
            latitude: 22.3193, longitude: 114.1694, accuracy: 12, context: context
        )
        var waiting: WaitingCardPayment?
        if !approved {
            let events = try context.fetch(FetchDescriptor<PaymentImportEvent>())
            let candidate = PaymentImportService.approvalCandidate(for: source, waitingEvents: events)
            waiting = candidate.payment
            try #require(waiting != nil)
            #expect(try PaymentImportService.approve(candidate, context: context) == .recorded)
        }
        let expenses = try context.fetch(FetchDescriptor<CentreExpense>())
        #expect(expenses.count == 1)
        let expense = try #require(expenses.first)
        if let waiting {
            #expect(waiting.latitude == expense.latitude)
            #expect(waiting.longitude == expense.longitude)
            #expect(waiting.locationAccuracy == expense.locationAccuracy)
            #expect(waiting.locationCapturedAt == expense.locationCapturedAt)
        }
        return expense
    }
}
