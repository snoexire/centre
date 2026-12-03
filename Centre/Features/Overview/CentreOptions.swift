import SwiftUI
import SwiftData
import Foundation
import CoreLocation
import UserNotifications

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
        "Bank transfer",
        "Other"
    ]
}
