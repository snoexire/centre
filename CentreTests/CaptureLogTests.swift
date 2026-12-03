import Foundation
import CoreLocation
import Testing
@testable import Centre

@Suite("Capture log")
@MainActor
struct CaptureLogTests {
    private let hongKong = TimeZone(identifier: "Asia/Hong_Kong")!
    private let allowed = CaptureLogEntry.Authorization(status: .whileUsing, isReducedAccuracy: false)

    private func temporaryStore() -> (CaptureLogStore, URL) {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "CaptureLogTests-\(UUID().uuidString)")
            .appending(path: "CaptureLog.json")
        return (CaptureLogStore(fileURL: url, isEnabled: true), url)
    }

    private func sample(_ index: Int) -> CaptureLogEntry {
        CaptureLogRecorder.locationSampleEntry(
            source: .testCapture,
            context: "Sample \(index)",
            location: nil,
            locationStatus: "None",
            outcomeDetail: "Test",
            authorization: allowed,
            now: Date(timeIntervalSince1970: TimeInterval(index)),
            timeZone: hongKong
        )
    }

    @Test("A saved Octopus payment creates a complete entry with the supplied location")
    func paymentEntryCreation() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let fix = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 22.41913, longitude: 114.21049),
            altitude: 0,
            horizontalAccuracy: 12,
            verticalAccuracy: -1,
            timestamp: now.addingTimeInterval(-8)
        )

        let entry = CaptureLogRecorder.paymentEntry(
            title: "Card label",
            subtitle: "SOME MERCHANT",
            body: "HK$38.00",
            notificationDate: now,
            source: .shortcutInput,
            suppliedLocation: fix,
            importMessage: "Payment saved in Centre.",
            importError: nil,
            notificationRequested: false,
            authorization: allowed,
            now: now,
            timeZone: hongKong
        )

        #expect(entry.kind == .payment)
        #expect(entry.source == .shortcutInput)
        #expect(entry.timeZoneIdentifier == "Asia/Hong_Kong")
        #expect(entry.outcome == .saved)
        #expect(entry.locationOrigin == .payment)
        #expect(entry.location?.horizontalAccuracy == 12)
        #expect(entry.locationAge == 8)
        #expect(entry.rawInput.contains(.init(name: "Notification subtitle", value: "SOME MERCHANT")))
        #expect(entry.placeDecision.reason == .closestWithinRadius)
        #expect(entry.placeDecision.chosenPlaceID == "mc-canteen")
        #expect(entry.plainText.contains("Asia/Hong_Kong"))
        #expect(entry.plainText.contains("mc-canteen"))

        let (store, url) = temporaryStore()
        store.append(entry)
        #expect(store.entries == [entry])

        // A fresh store reads the same entry back from disk.
        #expect(CaptureLogStore(fileURL: url, isEnabled: true).entries == [entry])

        store.clear()
        #expect(store.entries.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("The log keeps only the newest 200 entries")
    func entryCap() {
        let (store, url) = temporaryStore()
        for index in 0..<(CaptureLogStore.maximumEntries + 25) {
            store.append(sample(index))
        }

        #expect(store.entries.count == 200)
        #expect(store.entries.first?.rawInput.first?.value == "Sample 224")
        #expect(store.entries.last?.rawInput.first?.value == "Sample 25")
        #expect(CaptureLogStore(fileURL: url, isEnabled: true).entries.count == 200)
        store.clear()
    }

    @Test("A disabled store records nothing")
    func disabledStore() {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "CaptureLogTests-\(UUID().uuidString).json")
        let store = CaptureLogStore(fileURL: url, isEnabled: false)
        store.append(sample(1))
        #expect(store.entries.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("A payment without location is marked missing and has no place")
    func missingLocation() {
        let entry = CaptureLogRecorder.paymentEntry(
            title: "Octopus",
            subtitle: "",
            body: "",
            notificationDate: Date(),
            source: .shortcutInput,
            suppliedLocation: nil,
            importMessage: "Payment format not supported yet. No expense recorded.",
            importError: nil,
            notificationRequested: false,
            authorization: .init(status: .denied, isReducedAccuracy: false),
            timeZone: hongKong
        )

        #expect(entry.location == nil)
        #expect(entry.locationAge == nil)
        #expect(entry.locationOrigin == .missing)
        #expect(entry.placeDecision.reason == .locationMissing)
        #expect(entry.placeDecision.chosenPlaceID == nil)
        #expect(entry.placeDecision.candidates.isEmpty)
        #expect(entry.outcome == .skipped)
        #expect(entry.plainText.contains("Origin: Missing"))
        #expect(entry.plainText.contains("Denied"))
    }

    @Test("A location far from campus gives no place match")
    func noPlaceMatch() {
        // Central, Hong Kong Island: well outside every bundled CUHK radius.
        let decision = CapturePlaceDecision.decide(
            merchant: "Some shop",
            location: .init(
                latitude: 22.28190,
                longitude: 114.15800,
                horizontalAccuracy: 10,
                fixTimestamp: Date()
            )
        )

        #expect(decision.reason == .noMatch)
        #expect(decision.chosenPlaceID == nil)
        #expect(decision.candidates.isEmpty)
    }

    @Test("Merchant alias picks the alias group venue when within radius")
    func merchantAlias() {
        // Between SHHO and Morningside with broad accuracy, so both groups are
        // within radius; the FOTD alias selects the Morningside venue.
        let decision = CapturePlaceDecision.decide(
            merchant: "FOTD CUHK",
            location: .init(
                latitude: 22.41850,
                longitude: 114.21030,
                horizontalAccuracy: 60,
                fixTimestamp: Date()
            )
        )

        #expect(decision.reason == .merchantAlias)
        #expect(decision.aliasGroup == "MC")
        #expect(decision.chosenPlaceID.flatMap(CentrePlaceCatalog.place(withID:))?.group == .mc)
    }

    @Test("Broad accuracy is reported instead of a match")
    func accuracyTooBroad() {
        let decision = CapturePlaceDecision.decide(
            merchant: nil,
            location: .init(
                latitude: 22.41913,
                longitude: 114.21049,
                horizontalAccuracy: 150,
                fixTimestamp: Date()
            )
        )

        #expect(decision.reason == .accuracyTooBroad)
        #expect(decision.chosenPlaceID == nil)
        #expect(!decision.candidates.isEmpty)
        #expect(decision.candidates.allSatisfy { !$0.isWithinRadius })
    }

    @Test("Import messages map to outcomes", arguments: [
        ("Payment saved in Centre.", false, CaptureLogEntry.Outcome.saved),
        ("Latest HSBC payment saved for review. No expense added to spending.", false, .savedForReview),
        ("Latest HSBC payment saved for review. No expense added to spending.", true, .notificationRequested),
        ("This notification was already recorded.", false, .skipped),
        ("Journey in progress. No expense recorded.", false, .skipped)
    ])
    func outcomeMapping(message: String, notified: Bool, expected: CaptureLogEntry.Outcome) {
        #expect(
            CaptureLogRecorder.outcome(forImportMessage: message, notificationRequested: notified)
                == expected
        )
    }
}
