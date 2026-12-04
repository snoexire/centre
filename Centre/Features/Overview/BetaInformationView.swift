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
                Text("Centre stores expense amounts, recipients, places, categories, payment methods and dates in its local database. When supplied, payment coordinates, location accuracy and a capture time are stored with the expense.")
                Text("Card settings store notification labels, recording preferences and approval state. Import history stores notification dates, duplicate-detection fingerprints and processing results. A card payment waiting for approval keeps its parsed details and location until it is approved, replaced or discarded; they are then cleared.")
                Text("Raw notification text is not stored. Copies kept by earlier builds are cleared when Centre opens. Your monthly budget and college are stored in local app preferences.")
            }
            Section("Places Centre learns") {
                Text("When you place a card payment yourself, Centre remembers the shop name with its college and place type, and the spot of a vending machine you mark. These are kept in app preferences on this iPhone and used to suggest places.")
                Text("With Help improve places on (the default), Centre also sends each newly learned place to Centre's public iCloud database: the shop name with its college and place type, or a vending machine's college and spot. Apple attaches an iCloud identifier unique to Centre, which doesn't reveal your name or Apple Account. Amounts, dates, cards and payments are never sent. Switch it off any time in the Control panel.")
            }
            Section("Shortcuts and permissions") {
                Text("The external Shortcut passes notification title, subtitle, body and date into Record Payment in Centre, optionally with location. Centre rejects oversized text, future dates and invalid coordinates. It does not read Wallet notifications itself.")
                Text("Choosing Nearby in the CUHK place picker requests location access for nearby suggestions. You can type a place or browse without it. Location suggestions may be inaccurate.")
                Text("Centre requests notification permission for new-card review alerts. Card labels may appear in those alerts. Detected cards remain available in Cards to record.")
            }
            Section("Services and device backups") {
                Text("This build has no cloud sync, account, analytics or remote catalog. Campus places come from the catalog bundled with Centre (© OpenStreetMap contributors).")
                Text("For an Octopus payment with usable coordinates and no nearby campus match, opening its details can request an address hint from Apple MapKit using those coordinates.")
                Text("When the beta Capture Log is on, it keeps up to 200 recent diagnostic entries, including notification text and locations, on this iPhone. It is excluded from device backups and can be cleared from the Capture Log.")
            }
            Section("Deletion controls") {
                Text("Delete transactions from the transaction list or detail screen. Forget learned places in the Control panel. Removing a card stops future recording for that label and discards its waiting payment.")
                Text("Deleting an expense does not clear its import fingerprint, so replaying the same notification may still be treated as a duplicate.")
            }
            Section("Privacy and deletion enquiries") {
                Text("Contact the beta owner for privacy questions or deletion enquiries.")
                CentreContactLink()
            }
            Section("Draft information") {
                Text("This Privacy information describes the current beta and is a draft pending owner and legal review.")
            }
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }
}
