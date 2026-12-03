import Foundation

// A card merchant Centre recognises, so the payment can be logged
// without asking "What was it for?".
struct CampusMerchantRule {
    enum Kind {
        // A known venue on campus. The expense gets this place and
        // the category of the venue's first service.
        case campus(placeID: String)

        // A merchant with no physical place (for example delivery apps).
        case online(category: String)
    }

    let keyword: String
    let kind: Kind

    // A card hold this merchant refunds later (for example the HK$1.00
    // IVM vending machine deposit). Matching charges are not recorded.
    var refundedHoldInCents: Int? = nil
}

enum CampusMerchantAliases {
    // Add new card merchant keywords here, one line each.
    // Matching ignores case and needs whole words, so "IVM" does not
    // match inside a longer word.
    static let rules: [CampusMerchantRule] = [
        CampusMerchantRule(keyword: "FOTD", kind: .campus(placeID: "mc-canteen")),
        CampusMerchantRule(keyword: "SOCIAL CORNER", kind: .campus(placeID: "mc-cafe")),
        CampusMerchantRule(
            keyword: "IVM",
            kind: .campus(placeID: "mc-vending-1"),
            refundedHoldInCents: 100
        ),
        CampusMerchantRule(keyword: "KEETA", kind: .online(category: "Food"))
    ]

    static func rule(for merchant: String) -> CampusMerchantRule? {
        let text = merchant.uppercased()
        return rules.first { rule in
            let keyword = NSRegularExpression.escapedPattern(
                for: rule.keyword.uppercased()
            )
            return text.range(
                of: "(?<![A-Z0-9])\(keyword)(?![A-Z0-9])",
                options: .regularExpression
            ) != nil
        }
    }

    static func group(for merchant: String) -> CentrePlaceGroup? {
        guard case .campus(let placeID)? = rule(for: merchant)?.kind else {
            return nil
        }
        return CentrePlaceCatalog.place(withID: placeID)?.group
    }

    // The merchant text and category to save for a recognised merchant,
    // or nil when Centre should ask the user.
    static func autoClassification(
        for merchant: String
    ) -> (merchant: String, category: String)? {
        guard let rule = rule(for: merchant) else { return nil }

        switch rule.kind {
        case .online(let category):
            return (merchant, category)

        case .campus(let placeID):
            guard let place = CentrePlaceCatalog.place(withID: placeID),
                  let service = place.services.first else {
                return nil
            }
            return (
                ExpensePlaceAnnotation.applying(
                    group: place.group,
                    service: service.rawValue,
                    preserving: merchant
                ),
                service.category
            )
        }
    }

    static func isRefundedHold(
        merchant: String,
        amountInCents: Int
    ) -> Bool {
        guard let hold = rule(for: merchant)?.refundedHoldInCents else {
            return false
        }
        return amountInCents == hold
    }
}
