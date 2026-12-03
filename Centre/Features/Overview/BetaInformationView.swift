import SwiftUI
import Foundation

enum CentreVersion {
    static func description(info: [String: Any]) -> String {
        let version = info["CFBundleShortVersionString"] as? String ?? "Unknown"
        let build = info["CFBundleVersion"] as? String ?? "Unknown"
        return "\(version) (\(build))"
    }
}

struct BetaTermsView: View {
    var body: some View {
        Form {
            Section("Centre Beta 1") {
                Text("Centre is prerelease software and may contain bugs, including incorrect or missing records. Beta availability and features may change.")
                Text("Check your expense records, amounts, categories and location suggestions against your own payment records. Keep any records you need independently.")
                Text("Centre is an expense-recording aid. It is not a bank or a financial adviser.")
            }
            Section("Feedback") {
                Text("Report issues or ask about this beta using the contact below. Check records against your own payment information when reporting a problem; avoid sending card details.")
                CentreContactLink()
            }
            Section("Draft information") {
                Text("These Beta Terms are a draft pending owner and legal review. Opening Centre does not indicate acceptance of terms.")
            }
        }
        .navigationTitle("Beta Terms")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CentrePrivacyView: View {
    var body: some View {
        Form {
            Section("Records on this device") {
                Text("Centre stores expense amounts, recipients, categories, payment methods and dates in its local SwiftData database. Place text is stored with recipient details. When supplied, payment coordinates, location accuracy and a capture time are also stored.")
                Text("Card settings store notification labels, recording preferences and approval state. Import history stores notification dates, duplicate-detection fingerprints, processing results and payment details. Import events can also retain raw notification titles, subtitles and bodies, including unsupported notifications.")
                Text("Raw-text expiry metadata does not currently trigger automatic deletion. There is no automatic retention cleanup in this build. Your monthly budget is stored in local app preferences.")
            }
            Section("Shortcuts and permissions") {
                Text("The external Shortcut passes notification title, subtitle, body and date into Record Payment in Centre. Optional location can also be passed. Centre parses these fields to record supported payments or retain a payment for review; it does not independently read Wallet notifications.")
                Text("Choosing Nearby in the CUHK place picker requests location access for nearby suggestions. You can type a place or browse without it. Imported coordinates can be saved with the payment and used for area suggestions. Location suggestions may be inaccurate.")
                Text("Centre requests notification permission for local alerts, including new-card review alerts. Card labels may appear in those alerts. You can manage alerts in system Settings; detected cards remain available in Cards to record.")
            }
            Section("Services and device backups") {
                Text("Expense records and payment imports are stored locally. Campus place suggestions use the catalog bundled with Centre. This build has no cloud expense sync, place-submission service, remote catalog downloads or analytics SDK.")
                Text("For an Octopus payment needing details with usable coordinates and no nearby campus match, opening transaction details can request an address hint through Apple MapKit using those coordinates. Notification scheduling errors may be written to the system console.")
                Text("Local app storage is separate from operating-system backup and diagnostic services. Centre does not configure or control your device backups or system diagnostic sharing. Review those settings with your device provider.")
            }
            Section("Deletion controls") {
                Text("Delete transactions from the transaction list or detail screen to remove those expense records. This does not erase import history or card settings.")
                Text("Deleting a card stops future recording for that label and discards its waiting payment from review. The card setting and import event are retained; some event metadata, including supplied coordinates, can remain. Existing expenses remain. Removing a budget clears the budget preference, not your transactions.")
                Text("This build has no tester-facing control to erase all import history or all app data. Deleting an expense does not clear its import fingerprint, so replaying the same notification may still be treated as a duplicate.")
            }
            Section("Privacy and deletion enquiries") {
                Text("Contact the beta owner for privacy questions or deletion enquiries. Review the deletion controls and retained import-history limitations above. No automatic deletion or retention period is promised.")
                CentreContactLink()
            }
            Section("Draft information") {
                Text("This Privacy information describes the inspected Beta 1 implementation and is a draft pending owner and legal review.")
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }
}
