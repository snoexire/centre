import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("Grocery aliases and manual category ownership")
@MainActor
struct GroceryCategoryTests {
    @Test("Only the curated merchant families and supported variations match",
          arguments: ["Fusion", " \nFUSION\t", "Kmart", "K Mart", "K-Mart",
                      "7/11", "7 / 11", "7-Eleven", "7‑Eleven", "7 Eleven", "7eleven",
                      "Circle K", "CIRCLE  K", "Circle-K", "CircleK",
                      "ParknShop", "Park n Shop", "Park n Shops", "PARK'N'SHOP", "Park’nShop"])
    func groceryAliases(merchant: String) {
        #expect(GroceryMerchantCategory.category(for: merchant) == "Groceries")
    }

    @Test("Substring collisions and unverified transaction decorations do not match",
          arguments: ["", "Fusion Restaurant", "Confusion", "Kmarting", "Circle K Consulting",
                      "Park n Shopping", "7/110", "7-Eleven Cafe", "PARKNSHOP 1234",
                      "PAYMENT PARKNSHOP", "FOTD", "Uniqlo"])
    func conservativeNonmatches(merchant: String) {
        #expect(GroceryMerchantCategory.category(for: merchant) == nil)
    }

    @Test("Untouched category follows grocery matches and resets only generated choices")
    func automaticManualCategory() {
        var draft = ExpenseEditingDraft.empty()
        #expect(draft.category == "Other")
        #expect(draft.categorySource == .defaultValue)
        draft.setRecipient("Fusion")
        #expect(draft.category == "Groceries")
        #expect(draft.categorySource == .groceryRule)
        draft.setRecipient("Park n Shops")
        #expect(draft.category == "Groceries")
        draft.setRecipient("Uniqlo")
        #expect(draft.category == "Other")
        #expect(draft.categorySource == .defaultValue)
        draft.setRecipient("Circle K")
        draft.setRecipient("")
        #expect(draft.category == "Other")
    }

    @Test("Every category choice becomes user-owned, including the displayed Groceries value",
          arguments: ["Food", "Groceries", "Other"])
    func userCategoryWins(category: String) {
        var draft = ExpenseEditingDraft.empty()
        draft.setRecipient("Fusion")
        draft.setCategory(category)
        #expect(draft.categorySource == .userEntered)
        draft.setRecipient("Kmart")
        draft.setRecipient("Uniqlo")
        var selection = ExpensePlaceSelection()
        selection.selectVenue(id: "mc-cafe")
        draft.acceptPlaceSelection(selection)
        selection.clear()
        draft.acceptPlaceSelection(selection)
        #expect(draft.category == category)
        #expect(draft.categorySource == .userEntered)
    }

    @Test("Typed Place is never used as a recipient or grocery-category signal")
    func typedPlaceDoesNotCategorize() {
        var draft = ExpenseEditingDraft.empty()
        draft.setRecipient("Uniqlo")
        var selection = ExpensePlaceSelection()
        selection.enterManualPlace("Fusion")
        draft.acceptPlaceSelection(selection)
        #expect(draft.merchant == "Uniqlo")
        #expect(draft.category == "Other")
        #expect(selection.primaryCategories.isEmpty)
    }

    @Test("Saved categories reopen as user-owned without load-time grocery inference")
    func noHistoricalRecategorization() throws {
        let fixture = try RepositoryFixture()
        fixture.expense.merchant = "Fusion"
        fixture.expense.category = "Shopping"
        try fixture.appContext.save()
        let repository = LocalExpenseEditingRepository(container: fixture.container)
        var loaded = try #require(try repository.loadExpense(id: fixture.expense.notificationID))
        #expect(loaded.category == "Shopping")
        #expect(loaded.categorySource == .userEntered)
        loaded.setRecipient("ParknShop")
        #expect(loaded.category == "Shopping")
        let untouched = try #require(try repository.loadExpense(id: fixture.expense.notificationID))
        #expect(untouched.merchant == "Fusion")
        #expect(untouched.category == "Shopping")
    }

    @Test("Groceries persists, has an icon and is available in full category choices without a venue")
    func groceriesConsumers() throws {
        #expect(CentreOptions.categories.contains("Groceries"))
        #expect(CentreOptions.categories.contains("Food"))
        #expect(CentreOptions.categories.contains("Shopping"))
        #expect(categorySymbol("Groceries") == "basket.fill")
        let fullChoices = CentreOptions.categoryChoices(including: "Needs details")
        #expect(Set(CentreOptions.categories).isSubset(of: Set(fullChoices)))
        #expect(fullChoices.contains("Needs details"))
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(container: fixture.container)
        var draft = try #require(try repository.loadExpense(id: fixture.expense.notificationID))
        draft.setCategory("Groceries")
        let session = ExpenseEditingSession(draft: draft, repository: repository)
        #expect(session.save())
        let loaded = try #require(try repository.loadExpense(id: draft.notificationID))
        #expect(loaded.category == "Groceries")
        #expect(loaded.categorySource == .userEntered)
        let groceries = try ModelContext(fixture.container).fetch(
            FetchDescriptor<CentreExpense>(predicate: #Predicate { $0.category == "Groceries" })
        )
        #expect(groceries.count == 1)
        #expect(groceries.reduce(0) { $0 + $1.amountInCents } == 1234)
    }

    @Test("Venue primary categories use only explicitly selected catalog services")
    func venueCategories() {
        var selection = ExpensePlaceSelection()
        #expect(selection.primaryCategories.isEmpty)
        selection.enterManualPlace("MC")
        #expect(selection.primaryCategories.isEmpty)
        selection.selectVenue(id: "cc-canteen")
        #expect(selection.primaryCategories == ["Food"])
        selection.selectVenue(id: "mc-residential-services")
        // The existing canonical category for both services is Bills.
        #expect(selection.primaryCategories == ["Bills"])
        #expect(selection.venue?.services == [.laundry, .collegeBills])
        selection.selectVenue(id: "cuhk-yia")
        #expect(selection.primaryCategories == ["Food", "Shopping"])
        #expect(!selection.primaryCategories.contains("Bills"))
        selection.enterManualPlace("Morningside College")
        #expect(selection.primaryCategories.isEmpty)
    }

    @Test("Nearby and browsing never select categories; venue changes preserve the user choice")
    func noProximityCategoryInference() {
        var picker = ExpensePlacePickerState(selection: ExpensePlaceSelection())
        var draft = ExpenseEditingDraft.empty()
        draft.setCategory("Groceries")
        let original = draft
        picker.requestNearby()
        picker.receiveNearby(latitude: 22.41853, longitude: 114.21031, accuracy: 0)
        _ = picker.venues(in: .mc)
        #expect(picker.selection.primaryCategories.isEmpty)
        #expect(draft == original)
        picker.selection.selectVenue(id: "cc-canteen")
        draft.acceptPlaceSelection(picker.selection)
        #expect(draft.category == "Groceries")
        #expect(draft.categorySource == .userEntered)
        #expect(CentreOptions.categoryChoices(including: draft.category).contains("Groceries"))
    }
}
