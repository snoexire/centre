import CloudKit
import CoreLocation
import Foundation

// Sends places users teach Centre (shop names with their college and place
// type, vending machine spots) to Centre's public iCloud database, so the
// developer can add them to the built-in list for everyone.
// No amounts, dates, cards or payments are sent. Users can switch it off
// in the Control panel. Needs the iCloud (CloudKit) capability with the
// container below.
@MainActor
enum PlaceReporter {
    static let enabledKey = "centre.places.sendLearned"
    static let containerID = "iCloud.com.nonauthors.centre"

    private static var sending = false

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    // Safe to call often: does nothing when off, offline, signed out of
    // iCloud, already sending, or when there's nothing new.
    static func sendPending() async {
        guard isEnabled, !sending else { return }
        let machines = LearnedVendingMachines.unsent
        guard !machines.isEmpty || !LearnedMerchants.unsent.isEmpty else { return }

        sending = true
        defer { sending = false }

        let container = CKContainer(identifier: containerID)
        guard (try? await container.accountStatus()) == .available else { return }

        // A correction while checking iCloud can drop an answer below the upload threshold.
        let merchants = LearnedMerchants.unsent
        guard !merchants.isEmpty || !machines.isEmpty else { return }

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        var records: [CKRecord] = []
        var merchantFor: [CKRecord.ID: LearnedMerchants.Learned] = [:]
        var machineFor: [CKRecord.ID: CentrePlace] = [:]

        for merchant in merchants {
            let record = CKRecord(recordType: "LearnedMerchant")
            record["name"] = merchant.name
            record["group"] = merchant.group.rawValue
            record["service"] = merchant.service.rawValue
            record["appVersion"] = version
            records.append(record)
            merchantFor[record.recordID] = merchant
        }
        for machine in machines {
            let record = CKRecord(recordType: "VendingMachine")
            record["group"] = machine.group.rawValue
            record["location"] = CLLocation(latitude: machine.latitude, longitude: machine.longitude)
            record["appVersion"] = version
            records.append(record)
            machineFor[record.recordID] = machine
        }

        do {
            let (saved, _) = try await container.publicCloudDatabase.modifyRecords(
                saving: records, deleting: [], savePolicy: .allKeys, atomically: false
            )
            var sentMerchants: [LearnedMerchants.Learned] = []
            var sentMachines: [CentrePlace] = []
            for (id, result) in saved {
                guard case .success = result else { continue }
                if let merchant = merchantFor[id] { sentMerchants.append(merchant) }
                if let machine = machineFor[id] { sentMachines.append(machine) }
            }
            LearnedMerchants.markSent(sentMerchants)
            LearnedVendingMachines.markSent(sentMachines)
        } catch {
            // Offline or iCloud busy: try again next time.
        }
    }
}
