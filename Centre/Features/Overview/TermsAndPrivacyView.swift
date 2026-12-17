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
            Section("Centre Beta") {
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
            Section("Split") {
                Text("Split groups, their members, expenses and payments are kept on this iPhone. Your own spending is never part of a group.")
                Text("When you invite friends, the group is stored in your iCloud and shared with everyone who joins with its link or code. They see the group's names, expenses and payments and can add their own. The join code is kept in Centre's public iCloud database together with the group's link, so anyone with the code can join; send it only to people in the group.")
                Text("People in your groups see your name and, if you're a CUHK student, your college. Anyone in a group can share its link or code; whoever joins comes in with their own name, and anyone in the group can say a guest is someone who joined.")
                Text("When you add a friend who is on Centre to a group, Centre shares it with them automatically: the group's link is left for them in a shared group you're both in, so only that group's members can see it.")
                Text("For an expense in another currency, Centre asks frankfurter.app for that day's exchange rate. Only the two currency codes and the date are sent.")
            }
            Section("Shortcuts and permissions") {
                Text("The external Shortcut passes notification title, subtitle, body and date into Record Payment in Centre, optionally with location. Centre rejects oversized text, future dates and invalid coordinates. It does not read Wallet notifications itself.")
                Text("Choosing Nearby in the CUHK place picker requests location access for nearby suggestions. You can type a place or browse without it. Location suggestions may be inaccurate.")
                Text("Centre requests notification permission for new-card review alerts. Card labels may appear in those alerts. Detected cards remain available in Cards to record.")
            }
            Section("Services and device backups") {
                Text("Centre has no account, analytics or advertising. Your expenses are not synced to iCloud. Campus places come from the catalog bundled with Centre (© OpenStreetMap contributors). Hong Kong shop names come from Overture Maps Foundation data (CDLA Permissive 2.0, Apache 2.0).")
                Text("Centre uses Apple Maps on this iPhone to find the area and country and to identify shops for card payments. Opening an off-campus Octopus payment can send only the location and search radius to Centre’s server, which asks Google Maps for nearby shops. A random install ID limits requests. When you pick a shop, Centre saves the name from Apple Maps or its own shop list. A name only Google has stays on this iPhone.")
            }
            Section("Deletion controls") {
                Text("Delete transactions from the transaction list or detail screen. Leave a Split group once you're settled up; a shared group stays in iCloud for the others. Removing a card stops future recording for that label and discards its waiting payment.")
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
