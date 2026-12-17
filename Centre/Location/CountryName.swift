import Foundation

nonisolated enum CountryName {
    static func display(code: String) -> String? {
        Locale.current.localizedString(forRegionCode: code.uppercased())
    }

    private static let countries = [
        "JPY": "JP", "KRW": "KR", "TWD": "TW", "THB": "TH", "SGD": "SG", "GBP": "GB",
        "CNY": "CN", "MOP": "MO", "AUD": "AU", "CAD": "CA", "NZD": "NZ", "CHF": "CH"
    ]

    static func fallback(currency: String?) -> String? {
        guard let currency, let code = countries[currency.uppercased()] else { return nil }
        return display(code: code)
    }

    @MainActor
    static func paidIn(_ expense: CentreExpense) -> String? {
        let name: String?
        if let code = expense.countryCode {
            guard code.uppercased() != "HK" else { return nil }
            name = display(code: code)
        } else {
            guard expense.latitude == nil || expense.longitude == nil else { return nil }
            name = fallback(currency: expense.originalCurrency)
        }
        return name.map { "Paid in \($0)" }
    }
}
