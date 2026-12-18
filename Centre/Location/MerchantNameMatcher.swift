import Foundation

nonisolated enum MerchantNameMatcher {
    // Compare brands before removing digits, especially for 7-11.
    private static let aliases: [[String]] = [
        ["STARBUCKS", "SBUX", "スターバックス"],
        ["MCDONALDS", "MCD", "MCDONALD", "マクドナルド"],
        ["7ELEVEN", "711", "SEVENELEVEN", "セブンイレブン"],
        ["LAWSON", "ローソン"],
        ["FAMILYMART", "ファミリーマート"],
        ["UNIQLO", "ユニクロ"],
        ["MUJI", "無印良品"],
        ["PACIFICCOFFEE", "太平洋咖啡"],
        ["MANNINGS", "萬寧"],
        ["WATSONS", "屈臣氏"],
        ["PARKNSHOP", "百佳"],
        ["WELLCOME", "惠康"]
    ]
    private static let ignored: Set<String> = [
        "HK", "HONGKONG", "LTD", "LIMITED", "CO", "COMPANY", "SHOP", "STORE", "BRANCH", "AND", "THE"
    ]

    static func match(merchant: String, among shops: [NearbyShop], abroad: Bool) -> NearbyShop? {
        guard let payment = Name(merchant) else { return nil }
        var match: NearbyShop?
        for shop in shops {
            guard let name = Name(shop.name), payment.matches(name, abroad: abroad) else { continue }
            guard match == nil else { return nil }
            match = shop
        }
        return match
    }

    /// Whether two map listings name the same shop, e.g. Google's
    /// "Pizza Maru (Langham Place)" and "Pizza Maru". Branch and mall notes
    /// in brackets or after " - " or " | " are ignored.
    static func sameShop(_ a: String, _ b: String) -> Bool {
        func core(_ raw: String) -> String {
            var text = raw.replacing(#/[(（\[【][^)）\]】]*[)）\]】]?/#, with: " ")
            for separator in [" - ", " | ", " – ", "｜"] {
                if let range = text.range(of: separator) { text = String(text[..<range.lowerBound]) }
            }
            // "agnès b. CAFÉ" and "Agnes B. Cafe" are the same shop.
            return text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil)
                .trimmingCharacters(in: .whitespaces)
        }
        let left = core(a), right = core(b)
        func compact(_ value: String) -> String {
            value.uppercased().filter { $0.isLetter || $0.isNumber }
        }
        if !compact(left).isEmpty, compact(left) == compact(right) { return true }
        guard let x = Name(left), let y = Name(right) else { return false }
        if let brand = x.brand, brand == y.brand { return true }
        // One name starts the other: "MING COURT" and "MING COURT MONG KOK",
        // but not the mall "LANGHAM PLACE" and "SWATCH LANGHAM PLACE".
        guard !x.words.isEmpty, !y.words.isEmpty else { return false }
        return x.words.starts(with: y.words) || y.words.starts(with: x.words)
    }

    private struct Name {
        let words: [String]
        let brand: Int?

        init?(_ raw: String) {
            // Same processor and address stripping as LearnedPlaces.normalizedName,
            // which is MainActor-isolated. Matching also runs off the main actor.
            let beforeAddress = raw.uppercased().prefix { $0 != "," }
            guard let descriptor = beforeAddress.split(separator: "*", omittingEmptySubsequences: false).last
            else { return nil }
            let text = descriptor.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let compact = text.filter { $0.isLetter || $0.isNumber }
            brand = aliases.firstIndex { variants in
                variants.contains { variant in
                    switch variant {
                    case "711": text.contains(#/(^|[^0-9])7[-\s]?11(?![0-9])/#)
                    case "MCD": text.split { !$0.isLetter }.contains("MCD")
                    default: compact.contains(variant)
                    }
                }
            }
            // Recognised two-character brand names (e.g. 萬寧) are unambiguous.
            guard text.count >= 3 || brand != nil else { return nil }
            words = text.replacing("'", with: "").replacing("’", with: "")
                .split { !$0.isLetter }.joined(separator: " ")
                .replacing("HONG KONG", with: "HONGKONG")
                .split(separator: " ").map(String.init).filter { !ignored.contains($0) }
            guard brand != nil || !words.isEmpty else { return nil }
        }

        func matches(_ other: Name, abroad: Bool) -> Bool {
            if let brand, brand == other.brand { return true }
            guard !words.isEmpty, !other.words.isEmpty else { return false }
            if Self.containsName(words, other.words) { return true }
            let left = Set(words), right = Set(other.words)
            let common = left.intersection(right).count
            if Double(common) / Double(max(left.count, right.count)) >= 0.6 { return true }
            guard abroad else { return false }
            let a = latin, b = other.latin
            guard !a.isEmpty, !b.isEmpty else { return false }
            if Self.containsName(a, b) { return true }
            let prefix = a.joined().prefix(5)
            return prefix.count == 5 && prefix == b.joined().prefix(5)
        }

        private static func containsName(_ a: [String], _ b: [String]) -> Bool {
            if a.contains(b) || b.contains(a) { return true }
            let left = a.joined(), right = b.joined()
            guard min(left.count, right.count) >= 6 else { return false }
            return left.contains(right) || right.contains(left)
        }

        private var latin: [String] {
            let text = words.joined(separator: " ")
            return (text.applyingTransform(.toLatin, reverse: false) ?? text)
                .folding(options: .diacriticInsensitive, locale: nil)
                .uppercased().split { !$0.isLetter }.map(String.init)
        }
    }
}
