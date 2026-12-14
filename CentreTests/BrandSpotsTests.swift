import CloudKit
import CoreLocation
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import Centre

@Suite("Brand spots", .serialized)
@MainActor
struct BrandSpotsTests {
    private let latitude = 22.3193
    private let longitude = 114.1694

    // Keep both stores isolated for the entire synchronous test, including
    // the shared reset and any card approval.
    private func withEmptyStores(_ test: () throws -> Void) rethrows {
        let oldBrands = BrandSpots.defaults
        let oldPlaces = LearnedPlaces.defaults
        let notifications = PaymentImportService.notifiesPayments
        let defaults = UserDefaults(suiteName: "BrandSpotsTests")!
        BrandSpots.defaults = defaults
        LearnedPlaces.defaults = defaults
        PaymentImportService.notifiesPayments = false
        LearnedPlaces.forgetAll()
        defer {
            LearnedPlaces.forgetAll()
            BrandSpots.defaults = oldBrands
            LearnedPlaces.defaults = oldPlaces
            PaymentImportService.notifiesPayments = notifications
        }
        try test()
    }

    private func north(_ meters: Double) -> Double {
        latitude + meters / 111_000
    }

    private func nearby(_ meters: Double = 0, accuracy: Double = 20) -> [BrandSpots.Spot] {
        BrandSpots.suggestions(latitude: north(meters), longitude: longitude, accuracy: accuracy)
    }

    private func stored() throws -> [BrandSpots.Spot] {
        guard let data = BrandSpots.defaults.data(forKey: "centre.brandSpots") else { return [] }
        return try JSONDecoder().decode([BrandSpots.Spot].self, from: data)
    }

    // Exercise the actual import, including both ways a card can be saved.
    @discardableResult
    private func record(
        _ subtitle: String, title: String = "Test Bank", accuracy: Double = 20, approved: Bool = true
    ) throws -> CentreExpense {
        let container = try ModelContainer(
            for: CentreExpense.self, PaymentImportEvent.self, PaymentSourceSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = ModelContext(container)
        let source = PaymentSourceSettings(
            notificationLabel: title, paymentType: "Credit card", recordingEnabled: approved
        )
        source.discoveryNotificationAttempted = true
        context.insert(source)
        try context.save()

        let date = Date()
        func submit() throws -> String {
            try PaymentImportService.record(
                title: title, subtitle: subtitle, body: "HK$45.00", date: date,
                latitude: latitude, longitude: longitude, accuracy: accuracy, context: context
            )
        }
        _ = try submit()
        if !approved {
            #expect(try stored().isEmpty)
            let events = try context.fetch(FetchDescriptor<PaymentImportEvent>())
            let candidate = PaymentImportService.approvalCandidate(for: source, waitingEvents: events)
            #expect(try PaymentImportService.approve(candidate, context: context) == .recorded)
            #expect(try PaymentImportService.approve(candidate, context: context) == .alreadyRecorded)
        }
        #expect(try submit() == "This notification was already recorded.")
        let expenses = try context.fetch(FetchDescriptor<CentreExpense>())
        return try #require(expenses.first)
    }

    @Test("Only a saved card payment starts a spot, once", arguments: [true, false])
    func recordedCard(approved: Bool) throws {
        try withEmptyStores {
            let expense = try record("MCDONALD'S #123", approved: approved)
            #expect(expense.merchant == "McDonald's")
            let spots = try stored()
            #expect(spots.map(\.name) == ["McDonald's"])
            #expect(spots.first?.category == "Food")
            #expect(spots.first?.taps.count == 1)
            #expect(spots.first?.lastSeen == expense.date)

            let octopus = try record("HK$45.00 Purchase", title: "Octopus")
            #expect(octopus.merchant == "Octopus purchase")
            #expect(octopus.category == "Needs details")
            #expect(try stored().first?.taps.count == 1)
        }
    }

    @Test("Vague locations, online brands, campus places and Octopus never start spots")
    func exclusions() throws {
        try withEmptyStores {
            try record("MCDONALD'S #123", accuracy: 100)
            try record("NETFLIX.COM")
            try record("HK$45.00 Purchase", title: "Octopus")
            try record("HK$12.40 for Train", title: "Octopus")
            try record("FOTD STARBUCKS")
            for _ in 1...3 {
                LearnedPlaces.rememberMerchant(merchant: "STARBUCKS CAMPUS", group: .na, service: .cafe)
            }
            let campus = try record("STARBUCKS CAMPUS")
            #expect(ExpensePlaceAnnotation.group(in: campus.merchant) == .na)
            #expect(try stored().isEmpty)
        }
    }

    // Synthetic saved payments for pin geometry and retention.
    private func payment(_ name: String, north meters: Double = 0, date: Date = Date()) -> CentreExpense {
        let expense = CentreExpense(
            amountInCents: 4500, merchant: name, category: "Needs details",
            paymentMethod: "Credit card", date: date
        )
        expense.paymentSourceLabel = "test bank"
        expense.latitude = north(meters)
        expense.longitude = longitude
        expense.locationAccuracy = 50
        return expense
    }

    @Test("Each brand clusters independently around the median of its last 20 taps")
    func clusters() throws {
        try withEmptyStores {
            BrandSpots.learn(from: payment("McDonald's"))
            BrandSpots.learn(from: payment("McDonald's", north: 10))
            let spot = try #require(nearby().first)
            #expect(spot.taps.count == 2)
            #expect(abs(spot.center.coordinate.latitude - north(5)) < 0.000001)
            BrandSpots.learn(from: payment("McDonald's", north: 60))
            BrandSpots.learn(from: payment("Starbucks", north: 5))
            #expect(try stored().count == 3)
            #expect(nearby(40, accuracy: 50).map(\.name) == ["McDonald's", "Starbucks"])
            #expect(nearby(40, accuracy: 50).first?.id != spot.id)

            for _ in 1...19 { BrandSpots.learn(from: payment("McDonald's", north: 15)) }
            let moved = try #require(nearby(15).first)
            #expect(moved.id == spot.id)
            #expect(moved.taps.count == 20)
            #expect(moved.taps.first?.latitude == north(10))
            #expect(moved.center.coordinate.latitude == north(15))
        }
    }

    @Test("Only the three nearest distinct brands in the capped accuracy radius are offered")
    func lookup() {
        withEmptyStores {
            BrandSpots.learn(from: payment("Starbucks"))
            #expect(nearby(44).count == 1)
            #expect(nearby(46).isEmpty)
            #expect(nearby(74, accuracy: 100).count == 1)
            #expect(nearby(76, accuracy: 100).isEmpty)
            #expect(nearby(0, accuracy: 101).isEmpty)
            BrandSpots.learn(from: payment("Starbucks", north: 30))
            BrandSpots.learn(from: payment("McDonald's", north: 20))
            BrandSpots.learn(from: payment("KFC", north: 35))
            BrandSpots.learn(from: payment("Watsons", north: 40))
            #expect(nearby().map(\.name) == ["Starbucks", "McDonald's", "KFC"])
            #expect(nearby(200).isEmpty)
        }
    }

    @Test("Only unfinished Octopus purchases get hints, and a filled-in campus habit wins")
    func detailSuggestions() throws {
        try withEmptyStores {
            BrandSpots.learn(from: payment("Starbucks"))
            let expense = try record("HK$45.00 Purchase", title: "Octopus")
            let detail = ExpenseDetailView(expense: expense)
            #expect(detail.brandSuggestions.map(\.name) == ["Starbucks"])
            expense.category = "Food"
            #expect(detail.brandSuggestions.isEmpty)
            expense.category = "Needs details"
            expense.paymentMethod = "Credit card"
            #expect(detail.brandSuggestions.isEmpty)
            expense.paymentMethod = "Octopus"
            for merchant in ["MTR", "Netflix"] {
                expense.merchant = merchant
                #expect(detail.brandSuggestions.isEmpty)
            }
            expense.merchant = "Octopus purchase"
            for count in 1...10 {
                LearnedPlaces.learnSpot(
                    CentrePlaceChoice(group: .na, service: .canteen),
                    latitude: latitude, longitude: longitude, accuracy: 10
                )
                if count == 3 {
                    #expect(detail.spotSuggestion?.strength == .listedFirst)
                    #expect(detail.brandSuggestions.count == 1)
                }
            }
            #expect(detail.spotSuggestion?.strength == .filledIn)
            #expect(detail.brandSuggestions.isEmpty)
        }
    }

    @Test("Confirmation updates only the selected pin and leaves reporter inputs alone")
    func confirmationAndPrivacy() throws {
        try withEmptyStores {
            for _ in 1...3 {
                LearnedPlaces.learn(
                    CentrePlaceChoice(group: .na, service: .vendingMachine), merchant: "Test vending",
                    latitude: latitude, longitude: longitude, accuracy: 10
                )
            }
            let merchants = LearnedPlaces.unsentMerchants
            let machines = LearnedPlaces.unsentVendingMachines
            let before = LearnedPlaces.defaults.data(forKey: LearnedPlaces.key)
            BrandSpots.learn(from: payment("Watsons", north: 70))
            BrandSpots.learn(from: payment("Watsons", north: 30))
            let expense = try record("HK$45.00 Purchase", title: "Octopus", accuracy: 30)
            let suggestion = try #require(ExpenseDetailView(expense: expense).brandSuggestions.first)
            BrandSpots.confirm(suggestion, for: expense)
            // A rough location (80 m) is suggested but never moves the pin.
            let rough = try record("HK$46.00 Purchase", title: "Octopus", accuracy: 80)
            BrandSpots.confirm(suggestion, for: rough)
            let spots = try stored()
            #expect(spots.count == 2)
            #expect(spots.first { $0.id == suggestion.id }?.taps.count == 2)
            #expect(spots.first { $0.id != suggestion.id }?.taps.count == 1)
            #expect(LearnedPlaces.defaults.data(forKey: LearnedPlaces.key) == before)
            #expect(LearnedPlaces.unsentMerchants == merchants)
            #expect(LearnedPlaces.unsentVendingMachines == machines)
            let batch = PlaceReporter.makeRecords(
                merchants: LearnedPlaces.unsentMerchants, machines: LearnedPlaces.unsentVendingMachines,
                version: "2.0"
            )
            #expect(batch.records.map(\.recordType) == ["LearnedMerchant", "VendingMachine"])
            #expect(Array(batch.merchantFor.values) == merchants)
            #expect(Array(batch.machineFor.values) == machines)
            LearnedPlaces.forgetAll()
            #expect(BrandSpots.defaults.data(forKey: BrandSpots.key) == nil)
            #expect(nearby().isEmpty)
        }
    }

    @Test("Loading drops expired spots and a delayed payment cannot move lastSeen back")
    func expiry() throws {
        try withEmptyStores {
            let recent = Date().addingTimeInterval(-364 * 86_400)
            BrandSpots.learn(from: payment("KFC", date: recent))
            BrandSpots.learn(from: payment("KFC", date: recent.addingTimeInterval(-3600)))
            BrandSpots.learn(from: payment("Watsons", date: Date().addingTimeInterval(-366 * 86_400)))
            #expect(nearby().map(\.name) == ["KFC"])
            let spots = try stored()
            #expect(spots.count == 1)
            #expect(spots.first?.lastSeen == recent)
        }
    }

    @Test("At most 300 pins survive, ordered by last sighting even for delayed payments")
    func capacity() throws {
        try withEmptyStores {
            let now = Date()
            for index in 0...300 {
                BrandSpots.learn(from: payment(
                    "KFC", north: Double(index) * 100, date: now.addingTimeInterval(-Double(index))
                ))
            }
            let spots = try stored()
            #expect(spots.count == 300)
            #expect(spots.map(\.lastSeen).min() == now.addingTimeInterval(-299))
            #expect(spots.map(\.lastSeen).max() == now)
        }
    }
}
