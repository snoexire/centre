import Testing
@testable import Centre

@Suite("Expense category tiles")
@MainActor
struct ExpenseCategoryTileTests {
    @Test("Tile data always exposes every canonical category in its stable order")
    func allCategoryTiles() {
        #expect(CentreOptions.categories == [
            "Food", "Groceries", "Transport", "Shopping", "Entertainment",
            "Bills", "Health", "Transfer", "Top-up", "Other"
        ])
        for selected in CentreOptions.categories {
            for suggestions in [[], ["Food"], ["Bills"], ["Groceries"]] {
                let tiles = ExpenseCategoryTiles(
                    selectedCategory: selected,
                    suggestedCategories: suggestions,
                    onSelect: { _ in }
                )
                #expect(tiles.categories == CentreOptions.categories)
                #expect(Set(tiles.categories).count == CentreOptions.categories.count)
                #expect(tiles.categories.contains("Groceries"))
            }
        }
        let legacy = ExpenseCategoryTiles(
            selectedCategory: "Needs details",
            suggestedCategories: [],
            onSelect: { _ in }
        )
        #expect(legacy.categories.first == "Needs details")
        #expect(Array(legacy.categories.dropFirst()) == CentreOptions.categories)
    }

    @Test("Transfer has its own icon")
    func transferSymbol() {
        #expect(categorySymbol("Transfer") == "arrow.left.arrow.right")
        #expect(categorySymbol("Transfer") != categorySymbol("Other"))
    }

    @Test("Explicit tile choices become user-owned, including the already selected category",
          arguments: ["Groceries", "Food", "Transfer", "Other"])
    func explicitTileChoice(category: String) {
        var draft = ExpenseEditingDraft.empty()
        draft.setRecipient("Fusion")
        #expect(draft.category == "Groceries")
        // This is the same explicit draft action wired to every tile. The
        // Groceries case intentionally chooses the already selected value.
        draft.setCategory(category)
        #expect(draft.categorySource == .userEntered)
        draft.setRecipient("Park n Shops")
        draft.setRecipient("Uniqlo")
        #expect(draft.category == category)
        #expect(draft.categorySource == .userEntered)
    }

    @Test("Venue changes only suggest tiles and never hide categories or overwrite a user choice")
    func venueChangesKeepAllTiles() {
        var draft = ExpenseEditingDraft.empty()
        draft.setCategory("Health")
        var selection = ExpensePlaceSelection()
        for id in ["cc-canteen", "mc-residential-services", "cuhk-yia"] {
            selection.selectVenue(id: id)
            draft.acceptPlaceSelection(selection)
            let tiles = ExpenseCategoryTiles(
                selectedCategory: draft.category,
                suggestedCategories: selection.primaryCategories,
                onSelect: { _ in }
            )
            #expect(tiles.categories == CentreOptions.categories)
            #expect(tiles.selectedCategory == "Health")
            #expect(draft.categorySource == .userEntered)
        }
        selection.enterManualPlace("Mong Kok")
        draft.acceptPlaceSelection(selection)
        let customPlaceTiles = ExpenseCategoryTiles(
            selectedCategory: draft.category,
            suggestedCategories: selection.primaryCategories,
            onSelect: { _ in }
        )
        #expect(customPlaceTiles.categories == CentreOptions.categories)
        #expect(customPlaceTiles.suggestedCategories.isEmpty)
        #expect(draft.category == "Health")
    }

    @Test("A saved tile-selected category reopens unchanged and remains user-owned",
          arguments: ["Bills", "Transfer"])
    func savedTileCategory(category: String) throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(container: fixture.container)
        var draft = try #require(try repository.loadExpense(id: fixture.expense.notificationID))
        draft.setCategory(category)
        draft.paymentMethod = "PayMe"
        let session = ExpenseEditingSession(draft: draft, repository: repository)
        #expect(session.save())
        var reopened = try #require(try repository.loadExpense(id: draft.notificationID))
        #expect(reopened.category == category)
        #expect(reopened.paymentMethod == "PayMe")
        #expect(reopened.categorySource == .userEntered)
        reopened.setRecipient("Fusion")
        let tiles = ExpenseCategoryTiles(
            selectedCategory: reopened.category,
            suggestedCategories: ["Food"],
            onSelect: { _ in }
        )
        #expect(tiles.selectedCategory == category)
        #expect(tiles.categories == CentreOptions.categories)
    }
}
