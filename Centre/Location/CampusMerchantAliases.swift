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
    // Short name saved instead of the bank's full merchant text.
    let name: String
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
        CampusMerchantRule(keyword: "FOTD", name: "FOTD", kind: .campus(placeID: "mc-canteen")),
        CampusMerchantRule(
            keyword: "SOCIAL CORNER",
            name: "Social Corner",
            kind: .campus(placeID: "mc-cafe")
        ),
        CampusMerchantRule(
            keyword: "IVM",
            name: "IVM",
            kind: .campus(placeID: "mc-vending-1"),
            refundedHoldInCents: 100
        ),
        // Ebeneezer's may appear under its official outlet name.
        CampusMerchantRule(
            keyword: "EBENEEZER",
            name: "Ebeneezer's",
            kind: .campus(placeID: "cc-lwc-halal")
        ),
        CampusMerchantRule(
            keyword: "HALAL FOOD OUTLET",
            name: "Ebeneezer's",
            kind: .campus(placeID: "cc-lwc-halal")
        ),
        CampusMerchantRule(keyword: "KEETA", name: "Keeta", kind: .online(category: "Food"))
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

    // Built-in rules first, then merchants the user has placed before.
    static func group(for merchant: String) -> CentrePlaceGroup? {
        if let rule = rule(for: merchant) {
            guard case .campus(let placeID) = rule.kind else { return nil }
            return CentrePlaceCatalog.place(withID: placeID)?.group
        }
        return LearnedPlaces.merchantPlace(for: merchant)?.group
    }

    // Campus rules win, then a name the user taught us, then a general brand.
    // Only the first two can identify a specific place.
    static func autoClassification(
        for merchant: String
    ) -> (merchant: String, category: String)? {
        guard let rule = rule(for: merchant) else {
            guard let learned = LearnedPlaces.merchantPlace(for: merchant),
                  let name = LearnedPlaces.normalizedName(merchant) else {
                return BrandMerchants.match(for: merchant).map { ($0.name, $0.category) }
            }
            return (
                ExpensePlaceAnnotation.applying(
                    group: learned.group,
                    service: learned.service.rawValue,
                    preserving: name.capitalized
                ),
                learned.service.category
            )
        }

        switch rule.kind {
        case .online(let category):
            return (rule.name, category)

        case .campus(let placeID):
            guard let place = CentrePlaceCatalog.place(withID: placeID),
                  let service = place.services.first else {
                return nil
            }
            return (
                ExpensePlaceAnnotation.applying(
                    group: place.group,
                    service: service.rawValue,
                    preserving: rule.name
                ),
                service.category
            )
        }
    }

    // Delivery apps and other merchants with no physical place.
    // Their payments never get a location.
    static func isOnline(merchant: String) -> Bool {
        let name = ExpensePlaceAnnotation.merchant(in: merchant)
        if let rule = rule(for: name) {
            if case .online = rule.kind { return true }
            return false
        }
        // A confirmed physical place also overrides an online brand's location policy.
        guard BrandMerchants.match(for: name)?.kind == .online else { return false }
        return LearnedPlaces.merchantPlace(for: name) == nil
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
