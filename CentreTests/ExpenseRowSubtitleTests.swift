import Foundation
import Testing
@testable import Centre

@MainActor
struct ExpenseRowSubtitleTests {
    private func octopusPayment() -> CentreExpense {
        CentreExpense(amountInCents: 3_200, merchant: "Octopus purchase", category: "Needs details",
                      paymentMethod: "Octopus", date: .now)
    }

    @Test func pickedShopUsesAreaOnlyWhenAvailable() {
        let expense = octopusPayment()
        expense.merchant = ExpensePlaceAnnotation.applying(place: "洪記", preserving: expense.merchant)
        #expect(ExpenseRow.title(for: expense) == "洪記")
        #expect(ExpenseRow.subtitle(for: expense) == "tap to add details")

        expense.areaName = "Mong Kok"
        #expect(ExpenseRow.subtitle(for: expense) == "Near Mong Kok · tap to add details")
    }

    @Test func campusPlaceUsesCatalogNameBeforeArea() {
        let expense = octopusPayment()
        expense.areaName = "Sha Tin"
        expense.merchant = ExpensePlaceAnnotation.applying(group: .mc, service: "Café", preserving: expense.merchant)
        #expect(ExpenseRow.subtitle(for: expense) == "Near Morningside Café · tap to add details")
    }
}
