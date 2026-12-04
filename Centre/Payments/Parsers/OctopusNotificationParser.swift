import Foundation

// Octopus notifications look like:
//   title "Octopus", subtitle "HK$62.00 Purchase" or "HK$12.40 for Train".
// The body only holds the remaining balance, so it is not read.
enum OctopusNotificationParser {
    static let parserID = "octopus.en.v1"

    private static let amountPattern =
        #/^HK\$\s*([0-9]+(?:,[0-9]{3})*)\.([0-9]{2})\s+(Purchase|for Train)$/#
            .ignoresCase()

    static func parse(
        title: String,
        subtitle: String,
        date: Date
    ) -> WalletNotificationRouter.Result {
        guard title.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare("Octopus") == .orderedSame else {
            return .unsupported
        }

        // Wallet sometimes uses non-breaking spaces.
        let subtitle = subtitle
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if subtitle.caseInsensitiveCompare("Trip in Progress") == .orderedSame {
            return .ignored(.journeyInProgress)
        }

        guard let match = subtitle.wholeMatch(of: amountPattern),
              let dollars = Int(match.1.replacing(",", with: "")),
              let cents = Int(match.2),
              dollars <= (Int.max - cents) / 100 else {
            return .unsupported
        }

        let amount = dollars * 100 + cents
        guard amount > 0 else { return .unsupported }

        let isTrain = match.3.lowercased() == "for train"

        return .payment(
            WalletNotificationRouter.Payment(
                amountInCents: amount,
                currencyCode: "HKD",
                merchant: isTrain ? "MTR" : "Octopus purchase",
                category: isTrain ? "Transport" : "Needs details",
                paymentMethod: "Octopus",
                date: date,
                parserID: parserID
            )
        )
    }
}
