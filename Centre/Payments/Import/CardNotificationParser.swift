import Foundation

enum CardNotificationParser {
    static func parse(
        title: String,
        subtitle: String,
        body: String,
        date: Date,
        paymentMethod: String
    ) -> WalletNotificationRouter.Payment? {
        let label = title.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        let merchant = subtitle.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        let amountText = body.trimmingCharacters(
            in: .whitespacesAndNewlines
        )

        // Octopus must continue through its existing parser.
        guard label.caseInsensitiveCompare("Octopus")
                != .orderedSame else {
            return nil
        }

        guard !label.isEmpty,
              label.count <= 100,
              !label.contains("\n"),
              !label.contains("\r"),
              !merchant.isEmpty else {
            return nil
        }

        guard let amountInCents = parseHKDAmount(
            amountText
        ) else {
            // Another currency (a Suica tap in Japan): keep it in that
            // currency. Centre turns it into an HK$ estimate later.
            guard let foreign = parseForeignAmount(amountText) else {
                return nil
            }
            return WalletNotificationRouter.Payment(
                amountInCents: foreign.minor,
                currencyCode: foreign.code,
                merchant: merchant,
                category: "Needs details",
                paymentMethod: paymentMethod,
                date: date,
                parserID: "card.fx.title-subtitle-amount.v1"
            )
        }

        return WalletNotificationRouter.Payment(
            amountInCents: amountInCents,
            currencyCode: "HKD",
            merchant: merchant,
            category: "Needs details",
            paymentMethod: paymentMethod,
            date: date,
            parserID: "card.hkd.title-subtitle-amount.v1"
        )
    }

    // Symbols that name one currency here. "$" alone is left out: in Hong
    // Kong it is HK$, and elsewhere it could be several dollars.
    private static let symbolCurrencies: [(symbol: String, code: String)] = [
        ("JP¥", "JPY"), ("CN¥", "CNY"), ("¥", "JPY"), ("￥", "JPY"), ("RMB", "CNY"),
        ("US$", "USD"), ("S$", "SGD"), ("A$", "AUD"), ("€", "EUR"), ("£", "GBP"),
        ("₩", "KRW"), ("฿", "THB")
    ]

    // "¥1,200", "JPY 1,200", "US$12.50", "€ 9.80". Amounts only; the
    // number must fit the currency's decimals.
    nonisolated static func parseForeignAmount(_ text: String) -> (minor: Int, code: String)? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 40 else { return nil }
        var code: String?
        var rest = trimmed
        for entry in symbolCurrencies where trimmed.hasPrefix(entry.symbol) {
            code = entry.code
            rest = String(trimmed.dropFirst(entry.symbol.count))
            break
        }
        if code == nil, trimmed.count > 3 {
            let prefix = String(trimmed.prefix(3))
            if prefix != "HKD", Money.currencies.contains(prefix) {
                code = prefix
                rest = String(trimmed.dropFirst(3))
            }
        }
        guard let code,
              rest.range(of: #"^[ \t]*[0-9]{1,3}(?:,[0-9]{3})*(?:\.[0-9]{1,2})?$|^[ \t]*[0-9]+(?:\.[0-9]{1,2})?$"#,
                         options: .regularExpression) != nil,
              let minor = Money.minorUnits(from: rest, currency: code),
              minor > 0, minor < 1_000_000_000 else { return nil }
        return (minor, code)
    }

    private static func parseHKDAmount(
        _ text: String
    ) -> Int? {
        let pattern =
            #"^HK\$[ \t]*(?:[0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)\.[0-9]{2}$"#

        guard text.range(
            of: pattern,
            options: .regularExpression
        ) != nil else {
            return nil
        }

        let number = String(text.dropFirst(3))
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: "")

        let parts = number.split(
            separator: ".",
            omittingEmptySubsequences: false
        )

        guard parts.count == 2,
              let whole = Int(parts[0]),
              let fraction = Int(parts[1]) else {
            return nil
        }

        let multiplication =
            whole.multipliedReportingOverflow(by: 100)

        guard !multiplication.overflow else {
            return nil
        }

        let addition =
            multiplication.partialValue
                .addingReportingOverflow(fraction)

        guard !addition.overflow,
              addition.partialValue > 0 else {
            return nil
        }

        return addition.partialValue
    }
}
