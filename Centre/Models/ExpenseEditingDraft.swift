import Foundation

struct ExpenseEditingDraft: Equatable, Sendable {
    let notificationID: String
    var amountInCents: Int
    var amountInput: String
    var merchant: String
    var category: String
    var paymentMethod: String
    var date: Date
    // The currency the amount field is in. For anything but HKD,
    // amountInCents is the HK$ estimate and rateToHKD is the rate used.
    var currencyCode: String = "HKD"
    var rateToHKD: Double? = nil

    // Editor-only provenance. Loaded expenses default to user-owned text.
    var recipientSource: RecipientSource = .userEntered
    var categorySource: CategorySource = .userEntered

    static let defaultCategory = "Other"

    enum CategorySource: Equatable, Sendable {
        case defaultValue
        case groceryRule
        case userEntered
    }

    enum RecipientSource: Equatable, Sendable {
        case userEntered
        case pickerVenue(id: String)
    }

    mutating func setRecipient(_ value: String) {
        merchant = value
        recipientSource = .userEntered
        refreshGroceryCategory()
    }

    mutating func acceptPlaceSelection(_ selection: ExpensePlaceSelection) {
        let wasGenerated: Bool
        if case .pickerVenue = recipientSource {
            wasGenerated = true
        } else {
            wasGenerated = false
        }

        if let venue = selection.venue {
            if wasGenerated || merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                merchant = venue.manualSelectionName
                recipientSource = .pickerVenue(id: venue.id)
            }
        } else if wasGenerated {
            // Clearing or switching to a custom area also clears the generated recipient.
            // A user-edited recipient is always preserved.
            merchant = ""
            recipientSource = .userEntered
        }
        refreshGroceryCategory()
    }

    mutating func setCategory(_ value: String) {
        category = value
        categorySource = .userEntered
    }

    private mutating func refreshGroceryCategory() {
        guard categorySource != .userEntered else { return }
        if let groceryCategory = GroceryMerchantCategory.category(for: merchant) {
            category = groceryCategory
            categorySource = .groceryRule
        } else if categorySource == .groceryRule {
            category = Self.defaultCategory
            categorySource = .defaultValue
        }
    }

    static func empty() -> ExpenseEditingDraft {
        ExpenseEditingDraft(
            notificationID: UUID().uuidString,
            amountInCents: 0,
            amountInput: "",
            merchant: "",
            category: defaultCategory,
            paymentMethod: "Octopus",
            date: Date(),
            categorySource: .defaultValue
        )
    }

    static func formattedAmount(_ amountInCents: Int) -> String {
        String(format: "%.2f", Double(amountInCents) / 100)
    }
}
