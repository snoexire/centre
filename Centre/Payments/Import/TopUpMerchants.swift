import Foundation

// Only card payments can be wallet top-ups. Octopus's own purchases
// also contain "Octopus" in their merchant name.
nonisolated enum TopUpMerchants {
    static let category = "Top-up"

    // A card top-up shows the merchant as exactly "Octopus", or the
    // company name ("Octopus Cards Ltd"). A shop that only has "Octopus"
    // in its name ("Octopus Bar") is a real purchase.
    static func isTopUp(merchant: String) -> Bool {
        let name = merchant.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return name == "octopus"
            || name.contains("octopus card")
            || name.contains("八達通")
            || name.contains("八达通")
    }

    static func classification(for merchant: String) -> (merchant: String, category: String)? {
        isTopUp(merchant: merchant) ? (merchant, category) : nil
    }
}
