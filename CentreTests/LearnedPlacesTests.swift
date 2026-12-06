import CoreLocation
import Foundation
import Testing
@testable import Centre

@Suite("Learned vending machines and home college", .serialized)
@MainActor
struct LearnedPlacesTests {
    // New Asia has no bundled vending machine pin.
    private let newAsia = (latitude: 22.42060, longitude: 114.20900)

    // Called first in every test: the stores are shared statics, and a
    // synchronous test body on the main actor runs without interleaving.
    private func reset() {
        LearnedVendingMachines.defaults = UserDefaults(suiteName: "LearnedPlacesTests")!
        LearnedVendingMachines.forgetAll()
        HomeCollege.defaults = UserDefaults(suiteName: "LearnedPlacesTests")!
        HomeCollege.defaults.removeObject(forKey: HomeCollege.key)
    }

    @Test("A precise vending machine payment is learned and then matched")
    func learnsPreciseLocation() {
        reset()
        #expect(LearnedVendingMachines.learn(
            group: .na, latitude: newAsia.latitude, longitude: newAsia.longitude, accuracy: 10
        ))
        let matches = CentrePlaceMatcher.matches(
            latitude: newAsia.latitude, longitude: newAsia.longitude, accuracy: 10
        )
        #expect(matches.first?.place.name == "New Asia Vending Machine")
        #expect(ExpensePlaceAnnotation.displayText(in: "Place: NA — Vending machine")
                == "New Asia Vending Machine")
    }

    @Test("Vague, invalid or duplicate locations are not learned")
    func skipsUnusableLocations() {
        reset()
        #expect(!LearnedVendingMachines.learn(
            group: .na, latitude: newAsia.latitude, longitude: newAsia.longitude, accuracy: 100
        ))
        #expect(!LearnedVendingMachines.learn(group: .na, latitude: nil, longitude: nil, accuracy: nil))
        #expect(LearnedVendingMachines.learn(
            group: .na, latitude: newAsia.latitude, longitude: newAsia.longitude, accuracy: 10
        ))
        // About 5 m away: the same machine.
        #expect(!LearnedVendingMachines.learn(
            group: .na, latitude: newAsia.latitude + 0.00005, longitude: newAsia.longitude, accuracy: 10
        ))
        // Next to a bundled Morningside machine.
        #expect(!LearnedVendingMachines.learn(
            group: .mc, latitude: 22.41890, longitude: 114.21040, accuracy: 10
        ))
        #expect(LearnedVendingMachines.places.count == 1)
    }

    @Test("Laundry and air-con are offered only in the home college")
    func residentialOnlyInHomeCollege() {
        reset()
        #expect(!CentrePlaceCatalog.places.contains { $0.id == "mc-residential-services" })
        #expect(CentrePlaceCatalog.generalPlace(in: .mc).services == [.vendingMachine])

        HomeCollege.defaults.set("MC", forKey: HomeCollege.key)
        defer { HomeCollege.defaults.removeObject(forKey: HomeCollege.key) }

        #expect(CentrePlaceCatalog.places.contains { $0.id == "mc-residential-services" })
        #expect(CentrePlaceCatalog.generalPlace(in: .mc).services
                == [.vendingMachine, .airConditioning, .laundry])
        #expect(CentrePlaceCatalog.generalPlace(in: .na).services == [.vendingMachine])
        // Saved choices still resolve whatever the home college.
        #expect(CentrePlaceCatalog.place(withID: "mc-residential-services") != nil)
    }
}
