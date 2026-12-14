import Foundation

// MARK: - Shared values

enum CentreOptions {
    static let categories = [
        "Food",
        "Groceries",
        "Transport",
        "Shopping",
        "Entertainment",
        "Bills",
        "Health",
        "Transfer",
        TopUpMerchants.category,
        "Other"
    ]

    static func categoryChoices(including current: String) -> [String] {
        categories.contains(current) ? categories : [current] + categories
    }

    static let paymentMethods = [
        "Octopus",
        "Credit card",
        "Debit card",
        "Cash",
        "FPS",
        "PayMe",
        "Alipay",
        "WeChat Pay",
        "Bank transfer",
        "Other"
    ]
}
