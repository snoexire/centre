import Foundation

// Only card payments can be wallet top-ups. Octopus's own purchases
// also contain "Octopus" in their merchant name.
nonisolated enum TopUpMerchants {
    static let category = "Top-up"

    static func isTopUp(merchant: String) -> Bool {
        merchant.lowercased().contains("octopus")
            || merchant.contains("八達通")
            || merchant.contains("八达通")
    }

    static func classification(for merchant: String) -> (merchant: String, category: String)? {
        isTopUp(merchant: merchant) ? (merchant, category) : nil
    }
}
