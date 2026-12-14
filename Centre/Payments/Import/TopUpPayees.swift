import Foundation

// People and accounts that are really you: your own AlipayHK wallet, a
// second bank account. Banks show your legal name ("KEMKAR, ANVAY
// ABHIJIT") while Centre knows you by whatever you typed in setup, so
// Centre never guesses. When you change a payment to Top-up, the name it
// was paid to is remembered, and later payments to that name are saved
// as Top-up too. Stays on this iPhone.
enum TopUpPayees {
    static var defaults: UserDefaults = .standard
    static let key = "centre.topUpPayees"

    // Names Centre fills in when the screen shows no payee. Learning one
    // would turn every unnamed payment into a top-up.
    private static let generic: Set<String> = [
        "payment", "alipayhk", "pay wechat", "payme", "fps transfer",
        "bank transfer", "octopus"
    ]

    // Same name whatever the order, case or punctuation:
    // "KEMKAR, ANVAY ABHIJIT" and "Anvay Abhijit Kemkar" match.
    static func normalized(_ name: String) -> String? {
        var cleaned = ""
        for character in name.lowercased() {
            cleaned.append(character.isLetter || character.isNumber ? character : " ")
        }
        let words: [String] = cleaned.split(separator: " ").map { String($0) }
        let joined = words.sorted().joined(separator: " ")
        guard !joined.isEmpty, !generic.contains(joined) else { return nil }
        return joined
    }

    static func contains(_ merchant: String) -> Bool {
        guard let name = normalized(merchant) else { return false }
        return saved.contains(name)
    }

    static func remember(_ merchant: String) {
        guard let name = normalized(merchant) else { return }
        var names = saved
        names.insert(name)
        // A few own accounts at most; the cap only guards against misuse.
        guard names.count <= 50 else { return }
        defaults.set(names.sorted(), forKey: key)
    }

    static func forget(_ merchant: String) {
        guard let name = normalized(merchant) else { return }
        var names = saved
        guard names.remove(name) != nil else { return }
        defaults.set(names.sorted(), forKey: key)
    }

    static func forgetAll() {
        defaults.removeObject(forKey: key)
    }

    private static var saved: Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }
}
