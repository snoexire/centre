import Foundation
import Testing
@testable import Centre

@Suite("College tier")
@MainActor
struct CollegeTierTests {
    @Test("Every college and hall has one pin for laundry and college bills")
    func onePinEach() {
        for group in HomeCollege.choices {
            let pins = CentrePlaceCatalog.bundledPlaces.filter { $0.group == group && $0.isResidential }
            #expect(pins.count == 1, "\(group.rawValue)")
            #expect(pins.first?.services == [.laundry, .collegeBills], "\(group.rawValue)")
            #expect(pins.first?.id == "\(group.rawValue.lowercased())-residential-services")
        }
    }

    @Test("College pins are on campus")
    func pinsOnCampus() {
        for place in CentrePlaceCatalog.bundledPlaces where place.isResidential {
            #expect((22.410...22.428).contains(place.latitude), "\(place.id)")
            #expect((114.198...114.213).contains(place.longitude), "\(place.id)")
        }
    }

    @Test("College bills count as Bills; old air-con answers still do")
    func billsCategory() {
        #expect(CentrePlaceService.collegeBills.category == "Bills")
        #expect(CentrePlaceService.airConditioning.category == "Bills")
        #expect(CentrePlaceService(rawValue: "Air conditioning") == .airConditioning)
        #expect(CentrePlaceService.collegeBills.isResidential)
        #expect(!CentrePlaceService.canteen.isResidential)
    }

    @Test("Edit expense offers laundry and bills only to college residents")
    func quickServices() {
        #expect(CentrePlaceCatalog.quickServices(home: nil) == [.canteen, .vendingMachine])
        #expect(CentrePlaceCatalog.quickServices(home: .ihouse)
                == [.canteen, .laundry, .collegeBills, .vendingMachine])
    }

    @Test("A college bill is named with the college")
    func billName() {
        let merchant = ExpensePlaceAnnotation.applying(group: .na, service: "College bills", preserving: "CUHK")
        #expect(ExpensePlaceAnnotation.placeName(in: merchant) == "New Asia College · College bills")
    }
}
