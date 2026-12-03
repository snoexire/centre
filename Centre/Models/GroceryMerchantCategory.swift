import Foundation

// Exact curated aliases only. This identifies a category, never a physical branch.
// Bank-specific prefixes/suffixes are deliberately unsupported without fixtures.
enum GroceryMerchantCategory {
    private static let aliases: Set<String> = [
        "fusion",
        "kmart", "k mart", "k-mart",
        "7/11", "7-11", "7-eleven", "7 eleven", "7eleven",
        "circle k", "circle-k", "circlek",
        "parknshop", "parknshops", "park n shop", "park n shops",
        "park'nshop", "park'n'shop", "park n' shop", "park n' shops"
    ]

    static func category(for merchant: String) -> String? {
        var normalized = merchant.replacingOccurrences(of: "’", with: "'")
        for hyphen in ["‐", "‑", "–", "—"] {
            normalized = normalized.replacingOccurrences(of: hyphen, with: "-")
        }
        normalized = normalized
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .lowercased(with: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(
                of: #"\s*([/-])\s*"#,
                with: "$1",
                options: .regularExpression
            )
        return aliases.contains(normalized) ? "Groceries" : nil
    }
}
