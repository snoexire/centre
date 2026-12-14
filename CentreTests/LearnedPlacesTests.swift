import CoreLocation
import Foundation
import Testing
@testable import Centre

@Suite("Learned spots and home college", .serialized)
@MainActor
struct LearnedPlacesTests {
    // New Asia has no bundled vending machine pin.
    private let newAsia = (latitude: 22.42060, longitude: 114.20900)
    // About 5 m north per step.
    private let step = 0.000045

    private let canteen = CentrePlaceChoice(group: .na, service: .canteen)
    private let cafe = CentrePlaceChoice(group: .na, service: .cafe)
    private let vending = CentrePlaceChoice(group: .na, service: .vendingMachine)

    // Called first in every test: the stores are shared statics, and a
    // synchronous test body on the main actor runs without interleaving.
    private func reset() {
        LearnedPlaces.defaults = UserDefaults(suiteName: "LearnedPlacesTests")!
        LearnedPlaces.forgetAll()
        HomeCollege.defaults = UserDefaults(suiteName: "LearnedPlacesTests")!
        HomeCollege.defaults.removeObject(forKey: HomeCollege.key)
    }

    @discardableResult
    private func tap(
        _ choice: CentrePlaceChoice,
        times: Int = 1,
        north steps: Double = 0,
        accuracy: Double = 10
    ) -> Bool {
        var learned = true
        for _ in 0..<times {
            learned = LearnedPlaces.learnSpot(
                choice,
                latitude: newAsia.latitude + steps * step,
                longitude: newAsia.longitude,
                accuracy: accuracy
            ) && learned
        }
        return learned
    }

    private func suggestion(north steps: Double = 0) -> LearnedPlaces.SpotSuggestion? {
        LearnedPlaces.spotSuggestion(
            latitude: newAsia.latitude + steps * step,
            longitude: newAsia.longitude,
            accuracy: 10
        )
    }

    @Test("A precise vending machine payment becomes a place that is matched")
    func learnsPreciseLocation() {
        reset()
        #expect(tap(vending, times: 2))
        // One or two answers never add a pin.
        #expect(LearnedPlaces.spotPlaces.isEmpty)
        #expect(tap(vending))
        let matches = CentrePlaceMatcher.matches(
            latitude: newAsia.latitude, longitude: newAsia.longitude, accuracy: 10
        )
        #expect(matches.first?.place.name == "New Asia Vending Machine")
        #expect(ExpensePlaceAnnotation.displayText(in: "Place: NA — Vending machine")
                == "New Asia Vending Machine")
    }

    @Test("Vague or invalid locations teach nothing; close taps share one spot")
    func skipsUnusableLocations() {
        reset()
        #expect(!tap(vending, accuracy: 100))
        #expect(!LearnedPlaces.learnSpot(vending, latitude: nil, longitude: nil, accuracy: nil))
        #expect(LearnedPlaces.defaults.data(forKey: LearnedPlaces.key) == nil)
        #expect(tap(vending, times: 2))
        #expect(tap(vending, north: 1))
        #expect(LearnedPlaces.spotPlaces.count == 1)
        // Next to a bundled Morningside machine: learned, but not a second pin.
        for _ in 1...3 {
            #expect(LearnedPlaces.learnSpot(
                CentrePlaceChoice(group: .mc, service: .vendingMachine),
                latitude: 22.41890, longitude: 114.21040, accuracy: 10
            ))
        }
        #expect(LearnedPlaces.spotPlaces.count == 1)
    }

    @Test("The pin is the median of the taps, so one stray tap barely moves it")
    func medianPin() throws {
        reset()
        tap(vending, times: 2)
        tap(vending, north: 4)
        let place = try #require(LearnedPlaces.spotPlaces.first)
        #expect(abs(place.latitude - newAsia.latitude) < 0.000001)
        // A tap more than 25 m from the pin starts a new spot.
        tap(vending, times: 3, north: 8)
        #expect(LearnedPlaces.spotPlaces.count == 2)
    }

    @Test("Three matching answers list it first; a wrong tap does not undo it")
    func listedFirst() {
        reset()
        tap(canteen, times: 2)
        #expect(suggestion() == nil)
        tap(canteen)
        #expect(suggestion() == .init(choice: canteen, strength: .listedFirst))
        tap(cafe)
        #expect(suggestion()?.choice == canteen)
        // Far from the spot: nothing.
        #expect(suggestion(north: 20) == nil)
    }

    @Test("Ten answers with 80% agreement fill the place in")
    func filledIn() throws {
        reset()
        tap(canteen, times: 9)
        #expect(suggestion()?.strength == .listedFirst)
        #expect(LearnedPlaces.spotClassification(
            merchant: "Octopus purchase", latitude: newAsia.latitude,
            longitude: newAsia.longitude, accuracy: 10
        ) == nil)
        tap(canteen)
        #expect(suggestion() == .init(choice: canteen, strength: .filledIn))
        let saved = try #require(LearnedPlaces.spotClassification(
            merchant: "Octopus purchase", latitude: newAsia.latitude,
            longitude: newAsia.longitude, accuracy: 10
        ))
        #expect(saved.category == "Food")
        #expect(ExpensePlaceAnnotation.group(in: saved.merchant) == .na)
        #expect(ExpensePlaceAnnotation.choice(inPlace: ExpensePlaceAnnotation.place(in: saved.merchant) ?? "")
                == canteen)

        // One wrong answer drops it back to listed first.
        tap(cafe)
        #expect(suggestion()?.strength == .listedFirst)
    }

    @Test("Only confirmed vending machine spots are sent, once")
    func vendingUploads() {
        reset()
        tap(canteen, times: 3)
        tap(vending, times: 2, north: 10)
        #expect(LearnedPlaces.unsentVendingMachines.isEmpty)
        tap(vending, north: 10)
        let pending = LearnedPlaces.unsentVendingMachines
        #expect(pending.count == 1)
        #expect(pending.first?.group == .na)
        LearnedPlaces.markVendingMachinesSent(pending)
        #expect(LearnedPlaces.unsentVendingMachines.isEmpty)
    }

    @Test("Vending machines saved by older versions move into the new store")
    func legacyVendingMachines() throws {
        reset()
        let old = """
        [{"id":"learned-vending-old","group":"NA","latitude":22.4206,"longitude":114.209}]
        """
        LearnedPlaces.defaults.set(Data(old.utf8), forKey: LearnedPlaces.legacyVendingKey)
        let place = try #require(LearnedPlaces.spotPlaces.first)
        #expect(place.id == "learned-vending-old")
        #expect(place.services == [.vendingMachine])
        #expect(LearnedPlaces.defaults.data(forKey: LearnedPlaces.legacyVendingKey) == nil)
        #expect(LearnedPlaces.defaults.data(forKey: LearnedPlaces.key) != nil)
        // Old pins count as confirmed; a new tap joins the same spot.
        #expect(LearnedPlaces.unsentVendingMachines.count == 1)
        tap(vending)
        #expect(LearnedPlaces.spotPlaces.count == 1)
    }

    @Test("Laundry and college bills are offered only in the home college")
    func residentialOnlyInHomeCollege() {
        reset()
        #expect(!CentrePlaceCatalog.places.contains { $0.id == "mc-residential-services" })
        #expect(CentrePlaceCatalog.generalPlace(in: .mc).services == [.vendingMachine])

        HomeCollege.defaults.set("MC", forKey: HomeCollege.key)
        defer { HomeCollege.defaults.removeObject(forKey: HomeCollege.key) }

        #expect(CentrePlaceCatalog.places.contains { $0.id == "mc-residential-services" })
        #expect(CentrePlaceCatalog.generalPlace(in: .mc).services
                == [.vendingMachine, .laundry, .collegeBills])
        #expect(CentrePlaceCatalog.generalPlace(in: .na).services == [.vendingMachine])
        // Saved choices still resolve whatever the home college.
        #expect(CentrePlaceCatalog.place(withID: "mc-residential-services") != nil)
    }
}
