import CloudKit
import CoreLocation
import Foundation
import Testing
@testable import Centre

@Suite("Place reporter", .serialized)
@MainActor
struct PlaceReporterTests {
    private func useTestDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "PlaceReporterTests")!
        defaults.removeObject(forKey: PlaceReporter.enabledKey)
        PlaceReporter.defaults = defaults
        return defaults
    }

    @Test("Sending is on until the user switches it off")
    func enabledByDefault() {
        let defaults = useTestDefaults()
        #expect(PlaceReporter.isEnabled)
        defaults.set(false, forKey: PlaceReporter.enabledKey)
        #expect(!PlaceReporter.isEnabled)
        defaults.set(true, forKey: PlaceReporter.enabledKey)
        #expect(PlaceReporter.isEnabled)
        PlaceReporter.defaults = .standard
    }

    @Test("A shop name sends only its name, college, type and app version")
    func merchantRecord() {
        let merchant = LearnedPlaces.LearnedMerchant(name: "NOODLE HOUSE", group: .uc, service: .cafe)
        let batch = PlaceReporter.makeRecords(merchants: [merchant], machines: [], version: "2.0")

        #expect(batch.records.count == 1)
        let record = batch.records[0]
        #expect(record.recordType == "LearnedMerchant")
        #expect(Set(record.allKeys()) == ["name", "group", "service", "appVersion"])
        #expect(record["name"] as? String == "NOODLE HOUSE")
        #expect(record["group"] as? String == CentrePlaceGroup.uc.rawValue)
        #expect(record["service"] as? String == CentrePlaceService.cafe.rawValue)
        #expect(record["appVersion"] as? String == "2.0")
        #expect(batch.merchantFor[record.recordID] == merchant)
    }

    @Test("A vending spot sends only its college, location and app version")
    func vendingRecord() {
        let machine = LearnedPlaces.LearnedVendingMachine(
            id: "spot-1", group: .na, latitude: 22.4206, longitude: 114.209
        )
        let batch = PlaceReporter.makeRecords(merchants: [], machines: [machine], version: "2.0")

        #expect(batch.records.count == 1)
        let record = batch.records[0]
        #expect(record.recordType == "VendingMachine")
        #expect(Set(record.allKeys()) == ["group", "location", "appVersion"])
        let location = record["location"] as? CLLocation
        #expect(location?.coordinate.latitude == 22.4206)
        #expect(location?.coordinate.longitude == 114.209)
        #expect(batch.machineFor[record.recordID] == machine)
    }

    @Test("Every record maps back to the answer it came from")
    func mixedBatch() {
        let merchants = [
            LearnedPlaces.LearnedMerchant(name: "A", group: .uc, service: .cafe),
            LearnedPlaces.LearnedMerchant(name: "B", group: .na, service: .canteen)
        ]
        let machines = [
            LearnedPlaces.LearnedVendingMachine(id: "x", group: .na, latitude: 22.42, longitude: 114.2)
        ]
        let batch = PlaceReporter.makeRecords(merchants: merchants, machines: machines, version: "")
        #expect(batch.records.count == 3)
        #expect(batch.merchantFor.count == 2)
        #expect(batch.machineFor.count == 1)
        #expect(Set(batch.records.map(\.recordID)).count == 3)
    }

    @Test("Nothing to send makes no records")
    func emptyBatch() {
        let batch = PlaceReporter.makeRecords(merchants: [], machines: [], version: "2.0")
        #expect(batch.records.isEmpty)
    }
}
