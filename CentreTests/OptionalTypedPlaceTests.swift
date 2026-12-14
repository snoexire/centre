import SwiftData
import Testing
@testable import Centre

@Suite("Optional typed place")
@MainActor
struct OptionalTypedPlaceTests {
    @Test("Empty or whitespace Place is optional and never satisfies Paid to",
          arguments: ["", " ", " \n\t "])
    func optionalPlace(input: String) {
        var selection = ExpensePlaceSelection()
        selection.enterManualPlace(input)
        #expect(selection.place == nil)
        #expect(selection.applying(to: "Uniqlo") == "Uniqlo")
        #expect(selection.canSave(merchant: "Uniqlo"))
        #expect(!selection.canSave(merchant: " \n "))
        selection.enterManualPlace("Mong Kok")
        #expect(!selection.canSave(merchant: ""))
    }

    @Test("Typing keeps editing whitespace but saves a trimmed Mong Kok place without GPS")
    func typedPlaceRoundTrip() throws {
        let fixture = try RepositoryFixture()
        var draft = ExpenseEditingDraft.empty()
        draft.setRecipient("Uniqlo")
        draft.amountInput = "25.00"
        draft.amountInCents = 2500
        var selection = ExpensePlaceSelection()
        selection.enterManualPlace("Mong ")
        #expect(selection.input == "Mong ")
        selection.enterManualPlace("  Mong Kok \n")
        draft.acceptPlaceSelection(selection)
        #expect(draft.merchant == "Uniqlo")
        #expect(selection.place == "Mong Kok")
        let savedDraft = selection.applying(to: draft)
        let expense = CentreExpense(
            amountInCents: savedDraft.amountInCents,
            merchant: savedDraft.merchant,
            category: savedDraft.category,
            paymentMethod: savedDraft.paymentMethod,
            date: savedDraft.date
        )
        fixture.appContext.insert(expense)
        try fixture.appContext.save()
        let repository = LocalExpenseEditingRepository(container: fixture.container)
        let reopened = try #require(try repository.loadExpense(id: expense.notificationID))
        #expect(ExpensePlaceAnnotation.place(in: reopened.merchant) == "Mong Kok")
        #expect(ExpensePlaceAnnotation.merchant(in: reopened.merchant) == "Uniqlo")
        #expect(expense.latitude == nil)
        #expect(expense.longitude == nil)
    }

    @Test("Editing a catalog place removes identity and only clears its untouched generated recipient")
    func editingSourceVenue() {
        var selection = ExpensePlaceSelection()
        selection.selectVenue(id: "mc-canteen")
        var draft = ExpenseEditingDraft.empty()
        draft.acceptPlaceSelection(selection)
        selection.enterManualPlace("Mong Kok")
        draft.acceptPlaceSelection(selection)
        #expect(selection.venueID == nil)
        #expect(selection.venue == nil)
        #expect(draft.merchant.isEmpty)
        #expect(draft.recipientSource == .userEntered)

        selection.selectVenue(id: "mc-canteen")
        draft.acceptPlaceSelection(selection)
        draft.setRecipient("My own recipient")
        selection.enterManualPlace("")
        draft.acceptPlaceSelection(selection)
        #expect(selection.place == nil)
        #expect(draft.merchant == "My own recipient")
    }

    @Test("Cancelling picker browsing preserves typed Place and the full parent draft")
    func cancellingWithTypedPlace() {
        var draft = ExpenseEditingDraft.empty()
        draft.setRecipient("Uniqlo")
        draft.amountInput = "29.50"
        draft.category = "Shopping"
        draft.paymentMethod = "Cash"
        var selection = ExpensePlaceSelection()
        selection.enterManualPlace(" Mong Kok ")
        let originalDraft = draft
        let originalSelection = selection
        var picker = ExpensePlacePickerState(selection: selection)
        _ = picker.venues(in: .cc)
        picker.query = "SHHO"
        picker.requestNearby()
        picker.receiveNearby(latitude: nil, longitude: nil, accuracy: nil)
        #expect(draft == originalDraft)
        #expect(selection == originalSelection)
    }
}
