import CloudKit
import CoreLocation
import Foundation

// Sends places users teach Centre (shop names with their college and place
// type, vending machine spots) to Centre's public iCloud database, so they
// can later help everyone. Only answers confirmed 3 times are sent, once.
// No amounts, dates, cards or payments are sent. Users can switch it off
// in the Control panel. Needs the iCloud (CloudKit) capability with the
// container below.
@MainActor
enum PlaceReporter {
    static let enabledKey = "centre.places.sendLearned"
    static let containerID = "iCloud.com.nonauthors.centre"

    private static var sending = false

    // Swapped in tests.
    static var defaults: UserDefaults = .standard

    static var isEnabled: Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    private static var hasPending: Bool {
        !LearnedPlaces.unsentMerchants.isEmpty || !LearnedPlaces.unsentVendingMachines.isEmpty
    }

    // Safe to call often: does nothing when off, offline, signed out of
    // iCloud, already sending, or when there's nothing new.
    static func sendPending() async {
        guard isEnabled, !sending, hasPending else { return }

        sending = true
        defer { sending = false }

        let container = CKContainer(identifier: containerID)
        guard (try? await container.accountStatus()) == .available else { return }

        // Read again: a correction while checking iCloud can change what is ready.
        let merchants = LearnedPlaces.unsentMerchants
        let machines = LearnedPlaces.unsentVendingMachines
        guard !merchants.isEmpty || !machines.isEmpty else { return }

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let batch = makeRecords(merchants: merchants, machines: machines, version: version)

        do {
            let (saved, _) = try await container.publicCloudDatabase.modifyRecords(
                saving: batch.records, deleting: [], savePolicy: .allKeys, atomically: false
            )
            let sentIDs = saved.compactMap { id, result in
                if case .success = result { id } else { nil }
            }
            LearnedPlaces.markMerchantsSent(sentIDs.compactMap { batch.merchantFor[$0] })
            LearnedPlaces.markVendingMachinesSent(sentIDs.compactMap { batch.machineFor[$0] })
        } catch {
            // Offline or iCloud busy: try again next time.
        }
    }

    struct Batch {
        var records: [CKRecord] = []
        var merchantFor: [CKRecord.ID: LearnedPlaces.LearnedMerchant] = [:]
        var machineFor: [CKRecord.ID: LearnedPlaces.LearnedVendingMachine] = [:]
    }

    // The records to upload. Only the place itself and the app version:
    // never an amount, date, card or payment.
    static func makeRecords(
        merchants: [LearnedPlaces.LearnedMerchant],
        machines: [LearnedPlaces.LearnedVendingMachine],
        version: String
    ) -> Batch {
        var batch = Batch()
        for merchant in merchants {
            let record = CKRecord(recordType: "LearnedMerchant")
            record["name"] = merchant.name
            record["group"] = merchant.group.rawValue
            record["service"] = merchant.service.rawValue
            record["appVersion"] = version
            batch.records.append(record)
            batch.merchantFor[record.recordID] = merchant
        }
        for machine in machines {
            let record = CKRecord(recordType: "VendingMachine")
            record["group"] = machine.group.rawValue
            record["location"] = CLLocation(latitude: machine.latitude, longitude: machine.longitude)
            record["appVersion"] = version
            batch.records.append(record)
            batch.machineFor[record.recordID] = machine
        }
        return batch
    }
}
