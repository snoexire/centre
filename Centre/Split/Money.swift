import Foundation

// Money in any currency, kept as whole minor units in an Int (cents, or
// yen for currencies without decimals).
nonisolated enum Money {
    // Currencies the free daily rates (European Central Bank) cover,
    // the ones students use most first.
    static let currencies = [
        "HKD", "CNY", "JPY", "KRW", "SGD", "THB", "MYR", "USD", "EUR", "GBP", "AUD", "CAD",
        "NZD", "CHF", "INR", "IDR", "PHP", "TRY", "SEK", "NOK", "DKK", "PLN", "CZK",
        "HUF", "ILS", "MXN", "BRL", "ZAR", "ISK", "RON", "BGN"
    ]

    private static let zeroDecimal: Set<String> = ["JPY", "KRW", "ISK"]

    static func fractionDigits(_ code: String) -> Int {
        zeroDecimal.contains(code) ? 0 : 2
    }

    // "HK$1,280.50", "¥3,400", "€12.00".
    static func format(_ minor: Int, _ code: String) -> String {
        let digits = fractionDigits(code)
        let value = Decimal(minor) / pow(10, digits)
        let locale = Locale(identifier: code == "HKD" ? "en_HK" : "en_US")
        return value.formatted(.currency(code: code).locale(locale).precision(.fractionLength(digits)))
    }

    // The currency's symbol on its own: "HK$", "¥".
    static func symbol(_ code: String) -> String {
        let locale = Locale(identifier: code == "HKD" ? "en_HK" : "en_US")
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale
        formatter.currencyCode = code
        return formatter.currencySymbol ?? code
    }

    // "Japanese Yen"
    static func name(_ code: String) -> String {
        Locale(identifier: "en_HK").localizedString(forCurrencyCode: code) ?? code
    }

    // "3,400" in JPY → 3400; "12.5" in HKD → 1250. Rejects more decimals
    // than the currency has, and silly sizes.
    static func minorUnits(from text: String, currency: String) -> Int? {
        let cleaned = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "")
        guard let decimal = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")),
              decimal > 0, decimal < 10_000_000_000 else { return nil }
        let scaled = decimal * pow(10, fractionDigits(currency))
        var rounded = scaled
        var copy = scaled
        NSDecimalRound(&rounded, &copy, 0, .plain)
        guard rounded == scaled else { return nil }
        return NSDecimalNumber(decimal: rounded).intValue
    }

    // Plain text for an amount field: 3400 JPY → "3400", 1250 HKD → "12.5".
    static func editableText(_ minor: Int, _ code: String) -> String {
        (Decimal(minor) / pow(10, fractionDigits(code)))
            .formatted(.number.grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    // An amount in another currency at a rate (1 unit of `from` = rate `to`).
    static func convert(_ minor: Int, from: String, to: String, rate: Decimal) -> Int {
        let major = Decimal(minor) / pow(10, fractionDigits(from))
        var result = major * rate * pow(10, fractionDigits(to))
        var copy = result
        NSDecimalRound(&result, &copy, 0, .plain)
        return NSDecimalNumber(decimal: result).intValue
    }
}

// Daily exchange rates from frankfurter.app (European Central Bank). Only
// the two currency codes and the date are sent; never amounts or names.
actor ExchangeRates {
    static let shared = ExchangeRates()

    private var cache: [String: Decimal] = [:]

    private struct Response: Decodable {
        let rates: [String: Decimal]
    }

    // 1 unit of `from` in `to`, on that day (or the latest before it).
    func rate(from: String, to: String, on date: Date) async throws -> Decimal {
        if from == to { return 1 }
        // Currency codes are three capital letters; anything else never leaves the phone.
        guard [from, to].allSatisfy({ $0.count == 3 && $0.allSatisfy { $0.isASCII && $0.isUppercase } }) else {
            throw URLError(.badURL)
        }
        let day = Self.dayFormatter.string(from: min(date, Date()))
        let key = "\(day)-\(from)-\(to)"
        if let cached = cache[key] { return cached }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.frankfurter.app"
        components.path = "/\(day)"
        components.queryItems = [URLQueryItem(name: "from", value: from), URLQueryItem(name: "to", value: to)]
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let rate = try JSONDecoder().decode(Response.self, from: data).rates[to],
              rate > 0 else {
            throw URLError(.badServerResponse)
        }
        cache[key] = rate
        return rate
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Hong_Kong")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
