import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("Manual expense place selection")
@MainActor
struct ManualExpensePlaceSelectionTests {
    @Test("Missing payment coordinates do not suggest a campus venue")
    func missingCoordinatesHaveNoPlaceMatch() {
        #expect(
            CentrePlaceMatcher.matches(
                latitude: nil,
                longitude: nil,
                accuracy: nil
            ).isEmpty
        )
    }

    @Test("Place selection preserves the merchant and can be corrected")
    func placeAnnotationPreservesMerchant() {
        let firstChoice = ExpensePlaceAnnotation.applying(
            group: .mc,
            service: "Canteen",
            preserving: "FOTD"
        )
        let correctedChoice = ExpensePlaceAnnotation.applying(
            place: "SHHO",
            preserving: firstChoice
        )

        #expect(firstChoice == "FOTD · Place: MC — Canteen")
        #expect(ExpensePlaceAnnotation.group(in: firstChoice) == .mc)
        #expect(correctedChoice == "FOTD · Place: SHHO")
        #expect(ExpensePlaceAnnotation.group(in: correctedChoice) == .shho)
        #expect(ExpensePlaceAnnotation.merchant(in: correctedChoice) == "FOTD")
    }

    @Test("Selecting a CUHK suggestion preserves the other expense fields")
    func selectingSuggestionPreservesExpenseFields() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let draft = ExpenseEditingDraft(
            notificationID: "expense-1",
            amountInCents: 1234,
            amountInput: "12.34",
            merchant: "Campus Shop",
            category: "Food",
            paymentMethod: "Octopus",
            date: date
        )
        var selection = ExpensePlaceSelection()
        #expect(selection.place == nil)

        selection.enterManualPlace("MC")
        let updatedDraft = selection.applying(to: draft)

        #expect(selection.place == "MC")
        #expect(updatedDraft.merchant == "Campus Shop · Place: MC")
        #expect(updatedDraft.notificationID == draft.notificationID)
        #expect(updatedDraft.amountInCents == draft.amountInCents)
        #expect(updatedDraft.amountInput == draft.amountInput)
        #expect(updatedDraft.category == draft.category)
        #expect(updatedDraft.paymentMethod == draft.paymentMethod)
        #expect(updatedDraft.date == draft.date)
        #expect(ExpensePlaceAnnotation.merchant(in: updatedDraft.merchant) == "Campus Shop")
    }

    @Test("Changing a saved place preserves merchant and expense fields")
    func changingSavedPlacePreservesExpenseFields() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let persistedMerchant = "FOTD · Place: MC — Canteen"
        var draft = ExpenseEditingDraft(
            notificationID: "expense-2",
            amountInCents: 4567,
            amountInput: "45.67",
            merchant: ExpensePlaceAnnotation.merchant(in: persistedMerchant),
            category: "Food",
            paymentMethod: "Credit Card",
            date: date
        )
        var selection = ExpensePlaceSelection(
            place: ExpensePlaceAnnotation.place(in: persistedMerchant)
        )

        selection.enterManualPlace("SHHO")
        draft = selection.applying(to: draft)

        #expect(draft.merchant == "FOTD · Place: SHHO")
        #expect(draft.notificationID == "expense-2")
        #expect(draft.amountInCents == 4567)
        #expect(draft.amountInput == "45.67")
        #expect(draft.category == "Food")
        #expect(draft.paymentMethod == "Credit Card")
        #expect(draft.date == date)
    }

    @Test("Manual place entry works without location and can be cleared")
    func manualAndUnsetPlaceSelection() {
        var selection = ExpensePlaceSelection()
        selection.enterManualPlace("Central")
        #expect(selection.applying(to: "Coffee Shop") == "Coffee Shop · Place: Central")

        selection.clear()
        #expect(selection.place == nil)
        #expect(selection.applying(to: "Coffee Shop") == "Coffee Shop")
    }

    @Test("Accepted CUHK coordinate keeps MC nearest and SHHO available")
    func acceptedCuhkCoordinateOrdering() {
        let matches = CentrePlaceMatcher.matches(
            latitude: 22.41853,
            longitude: 114.21031,
            accuracy: 0
        )

        #expect(matches.first?.place.group == .mc)
        #expect(matches.contains { $0.place.group == .shho })
    }

    @Test("Catalog names, abbreviations, accents and existing aliases work without coordinates",
          arguments: ["Morningside", "MC", "FOTD", "cafe", "SHHO", "YIA"])
    func catalogSearchWithoutCoordinates(query: String) {
        var picker = ExpensePlacePickerState(selection: ExpensePlaceSelection())
        picker.query = query
        #expect(!picker.searchResults.isEmpty)
        #expect(Set(picker.searchResults.map(\.id)).count == picker.searchResults.count)
        #expect(!picker.requestedNearby)
        #expect(picker.nearbyGroups.isEmpty)
        #expect(picker.selection.place == nil)
        if ["MC", "FOTD"].contains(query) {
            #expect(picker.searchResults.contains { $0.name == "Morningside Canteen" })
        }
        if query == "cafe" {
            #expect(picker.searchResults.contains { $0.name == "Morningside Café" })
        }
    }

    @Test("Empty search has no unfiltered venues and distinct catalog pins have unique labels")
    func boundedDeduplicatedSearch() {
        var picker = ExpensePlacePickerState(selection: ExpensePlaceSelection())
        #expect(picker.searchResults.isEmpty)
        picker.query = " \n "
        #expect(picker.searchResults.isEmpty)
        picker.query = "  Morningside Vending  "
        #expect(picker.searchResults.map(\.id) == ["mc-vending-1", "mc-vending-2"])
        #expect(Set(picker.searchResults.map(\.manualSelectionName)).count == 2)
        picker.query = "Central"
        #expect(picker.searchResults.isEmpty)
    }

    @Test("Custom places trim whitespace and reject blank entry without clearing a selection")
    func customPlaceValidation() {
        var picker = ExpensePlacePickerState(selection: ExpensePlaceSelection(place: "MC"))
        picker.query = " \n "
        #expect(picker.customPlace == nil)
        let acceptedBlank = picker.useCustomPlace()
        #expect(!acceptedBlank)
        #expect(picker.selection.place == "MC")
        picker.query = " \n Central \t"
        let acceptedCustomPlace = picker.useCustomPlace()
        #expect(acceptedCustomPlace)
        #expect(picker.selection.place == "Central")
    }

    @Test("Select, replace and clear change only the annotation")
    func selectionPreservesAllOtherDraftFields() {
        var draft = ExpenseEditingDraft.empty()
        draft.amountInput = "25.80"
        draft.amountInCents = 2580
        draft.merchant = "My own merchant text"
        draft.category = "Food"
        draft.paymentMethod = "Cash"
        let original = draft
        var selection = ExpensePlaceSelection()
        selection.enterManualPlace("Morningside Café")
        draft = selection.applying(to: draft)
        var expected = original
        expected.merchant = "My own merchant text · Place: Morningside Café"
        #expect(draft == expected)

        selection.enterManualPlace("Central")
        draft = selection.applying(to: draft)
        expected.merchant = "My own merchant text · Place: Central"
        #expect(draft == expected)
        selection.clear()
        #expect(selection.applying(to: draft) == original)
    }

    @Test("Discarding picker edits preserves the selection, full draft and saved expense")
    func pickerCancellationDoesNotWrite() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(container: fixture.container)
        let saved = try #require(try repository.loadExpense(id: fixture.expense.notificationID))
        var draft = saved
        draft.amountInput = "82.10"
        draft.category = "Shopping"
        draft.paymentMethod = "Cash"
        draft.date = Date(timeIntervalSince1970: 1_800_000_000)
        let untouchedDraft = draft
        let selection = ExpensePlaceSelection(place: "MC")
        var picker = ExpensePlacePickerState(selection: selection)
        picker.query = "Central"
        picker.useCustomPlace()
        picker.selection.clear()
        // Cancel dismisses local state without invoking a selection callback.
        #expect(selection.place == "MC")
        #expect(draft == untouchedDraft)
        #expect(try repository.loadExpense(id: saved.notificationID) == saved)
    }

    @Test("Cancelling the editor after changing place never updates the saved expense")
    func editorCancellationAfterPlaceChange() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(container: fixture.container)
        let saved = try #require(try repository.loadExpense(id: fixture.expense.notificationID))
        let session = ExpenseEditingSession(draft: saved, repository: repository)
        var changed = ExpensePlaceSelection(place: "Central").applying(to: saved)
        changed.amountInput = "98.76"
        changed.paymentMethod = "Cash"
        session.replaceDraft(changed)
        session.cancel()
        #expect(session.draft == changed)
        #expect(try repository.loadExpense(id: saved.notificationID) == saved)
        #expect(fixture.expense.merchant == saved.merchant)
    }

    @Test("Missing or denied location leaves catalog and custom selection usable")
    func unavailableLocationDoesNotBlockManualSelection() {
        var picker = ExpensePlacePickerState(selection: ExpensePlaceSelection(place: "MC"))
        picker.query = "SHHO"
        let results = picker.searchResults
        picker.requestNearby()
        // Denial, timeout and a missing fix all arrive without location coordinates.
        picker.receiveNearby(latitude: nil, longitude: nil, accuracy: nil)
        #expect(picker.nearbyMessage != nil)
        #expect(picker.nearbyGroups.isEmpty)
        #expect(picker.searchResults.map(\.id) == results.map(\.id))
        #expect(picker.selection.place == "MC")
        picker.selection.selectVenue(id: results[0].id)
        #expect(picker.selection.place == results[0].manualSelectionName)
        picker.query = "Central"
        let acceptedCustomPlace = picker.useCustomPlace()
        #expect(acceptedCustomPlace)
        #expect(picker.selection.place == "Central")
    }

    @Test("Off-campus and inaccurate locations leave manual selection usable",
          arguments: [0.0, 101.0])
    func noCandidatesDoesNotBlockCustomEntry(accuracy: Double) {
        var picker = ExpensePlacePickerState(selection: ExpensePlaceSelection())
        picker.requestNearby()
        picker.receiveNearby(latitude: 22.28, longitude: 114.16, accuracy: accuracy)
        #expect(picker.nearbyGroups.isEmpty)
        #expect(picker.nearbyMessage != nil)
        picker.query = "Central"
        let acceptedCustomPlace = picker.useCustomPlace()
        #expect(acceptedCustomPlace)
    }

    @Test("Nearby never preselects; MC comes first and expanded suggestions include SHHO")
    func nearbyOrderingAndExplicitSelection() {
        var picker = ExpensePlacePickerState(selection: ExpensePlaceSelection(place: "Central"))
        #expect(!picker.requestedNearby)
        picker.requestNearby()
        picker.receiveNearby(latitude: 22.41853, longitude: 114.21031, accuracy: 0)
        #expect(picker.visibleNearbyGroups == [.mc])
        picker.showsMoreNearby = true
        #expect(picker.visibleNearbyGroups.contains(.shho))
        #expect(Set(picker.nearbyGroups).count == picker.nearbyGroups.count)
        #expect(picker.selection.place == "Central")
    }

    @Test("Place-only annotation reloads, replaces and clears without redundant merchant text",
          arguments: ["", " \n "])
    func placeOnlyRoundTrip(merchantInput: String) {
        let selection = ExpensePlaceSelection(place: "Morningside Canteen")
        #expect(!selection.canSave(merchant: " \n "))
        let merchant = selection.applying(to: merchantInput)
        #expect(merchant == "Place: Morningside Canteen")
        #expect(ExpensePlaceAnnotation.place(in: merchant) == selection.place)
        #expect(ExpensePlaceAnnotation.merchant(in: merchant).isEmpty)
        #expect(ExpensePlaceSelection(place: "Central").applying(to: merchant) == "Place: Central")
        #expect(ExpensePlaceSelection().applying(to: merchant).isEmpty)
        #expect(!ExpensePlaceSelection().canSave(merchant: " \n "))
        #expect(ExpensePlaceSelection().canSave(merchant: "Lunch"))
    }

    @Test("A venue without merchant text saves and reloads through the editing repository")
    func saveVenueWithoutMerchant() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(container: fixture.container)
        var draft = try #require(try repository.loadExpense(id: fixture.expense.notificationID))
        draft.merchant = " \n "
        draft.paymentMethod = "Octopus"
        let selection = ExpensePlaceSelection(place: "Morningside Canteen")
        let session = ExpenseEditingSession(draft: selection.applying(to: draft), repository: repository)
        #expect(session.save())
        let saved = try #require(try repository.loadExpense(id: draft.notificationID))
        #expect(saved.merchant == "Place: Morningside Canteen")
        #expect(ExpensePlaceAnnotation.merchant(in: saved.merchant).isEmpty)
        #expect(ExpensePlaceAnnotation.place(in: saved.merchant) == selection.place)
        #expect(saved.paymentMethod == "Octopus")
    }

    @Test("Manual physical Octopus saves a place without coordinates or automatic payment records")
    func manualExpenseUsesOnlyAnnotation() throws {
        let fixture = try RepositoryFixture()
        var draft = ExpenseEditingDraft.empty()
        draft.amountInput = "12.34"
        draft.amountInCents = 1234
        draft.paymentMethod = "Octopus"
        let selected = ExpensePlaceSelection(place: "Morningside Café").applying(to: draft)
        let expense = CentreExpense(
            amountInCents: selected.amountInCents,
            merchant: selected.merchant,
            category: selected.category,
            paymentMethod: selected.paymentMethod,
            date: selected.date
        )
        fixture.appContext.insert(expense)
        try fixture.appContext.save()
        #expect(expense.latitude == nil)
        #expect(expense.longitude == nil)
        #expect(expense.locationAccuracy == nil)
        #expect(expense.locationCapturedAt == nil)
        #expect(expense.paymentMethod == "Octopus")
        #expect(try fixture.appContext.fetch(FetchDescriptor<PaymentImportEvent>()).isEmpty)
        #expect(try fixture.appContext.fetch(FetchDescriptor<PaymentSourceSettings>()).isEmpty)
    }

    @Test("An expense with a merchant and no place can still save")
    func saveWithoutPlace() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(container: fixture.container)
        let draft = try #require(try repository.loadExpense(id: fixture.expense.notificationID))
        let selection = ExpensePlaceSelection()
        #expect(selection.canSave(merchant: draft.merchant))
        let session = ExpenseEditingSession(draft: selection.applying(to: draft), repository: repository)
        #expect(session.save())
        #expect(try repository.loadExpense(id: draft.notificationID) == draft)
    }

    @Test("College and area browsing uses catalog membership without coordinates")
    func campusBrowsingWithoutCoordinates() {
        let picker = ExpensePlacePickerState(selection: ExpensePlaceSelection())
        // I-House and PGH have no pins yet, so they can't be browsed.
        #expect(picker.campusGroups == CentrePlaceGroup.allCases.filter { ![.ihouse, .pgh].contains($0) })
        #expect(picker.venues(in: .cc).first?.id == "cc-canteen")
        #expect(picker.venues(in: .cuhk).first?.id == "cuhk-yia")
        #expect(picker.venues(in: .mc).allSatisfy { $0.group == .mc })
        #expect(picker.venues(in: .wys).allSatisfy { $0.group == .wys })
        // Merely opening a group's venues leaves the purchase unselected.
        #expect(picker.selection.place == nil)
        #expect(picker.selection.venueID == nil)
        #expect(!picker.requestedNearby)
    }

    @Test("Coordinate-free venue search selects the same catalog record as browsing")
    func searchSelectsVerifiedVenue() throws {
        var picker = ExpensePlacePickerState(selection: ExpensePlaceSelection())
        picker.query = "FOTD"
        let venue = try #require(picker.searchResults.first { $0.id == "mc-canteen" })
        picker.selection.selectVenue(id: venue.id)
        var draft = ExpenseEditingDraft.empty()
        draft.acceptPlaceSelection(picker.selection)
        #expect(draft.merchant == "Morningside Canteen")
        #expect(picker.selection.place == "Morningside Canteen")
        #expect(picker.selection.venueID == "mc-canteen")
        #expect(!picker.requestedNearby)
    }

    @Test("Choosing a known venue fills empty Paid to and preserves other fields",
          arguments: ["", " \n "])
    func venueAutofillPreservesDraft(recipient: String) {
        var draft = ExpenseEditingDraft.empty()
        draft.merchant = recipient
        draft.amountInput = "25.80"
        draft.amountInCents = 2580
        draft.category = "Food"
        draft.paymentMethod = "Cash"
        let original = draft
        var selection = ExpensePlaceSelection()
        selection.selectVenue(id: "mc-canteen")
        draft.acceptPlaceSelection(selection)
        var expected = original
        expected.merchant = "Morningside Canteen"
        expected.recipientSource = .pickerVenue(id: "mc-canteen")
        #expect(draft == expected)
    }

    @Test("Changing venues replaces generated Paid to; clearing it restores normal validation")
    func changingAndClearingGeneratedRecipient() {
        var draft = ExpenseEditingDraft.empty()
        draft.amountInput = "15.00"
        draft.paymentMethod = "Octopus"
        let original = draft
        var selection = ExpensePlaceSelection()
        selection.selectVenue(id: "mc-canteen")
        draft.acceptPlaceSelection(selection)
        selection.selectVenue(id: "shho-cafe")
        draft.acceptPlaceSelection(selection)
        #expect(draft.merchant == "SHHO Café")
        #expect(draft.recipientSource == .pickerVenue(id: "shho-cafe"))
        selection.clear()
        draft.acceptPlaceSelection(selection)
        #expect(draft == original)
        #expect(!selection.canSave(merchant: draft.merchant))
    }

    @Test("Selecting, changing and clearing venue preserves custom Paid to")
    func customRecipientOwnership() {
        var draft = ExpenseEditingDraft.empty()
        draft.setRecipient("My recipient")
        draft.amountInput = "39.00"
        draft.category = "Shopping"
        let original = draft
        var selection = ExpensePlaceSelection()
        for id in ["mc-canteen", "shho-cafe"] {
            selection.selectVenue(id: id)
            draft.acceptPlaceSelection(selection)
            #expect(draft == original)
            let saved = selection.applying(to: draft)
            #expect(ExpensePlaceAnnotation.merchant(in: saved.merchant) == "My recipient")
            #expect(ExpensePlaceAnnotation.place(in: saved.merchant) == selection.place)
        }
        selection.clear()
        draft.acceptPlaceSelection(selection)
        #expect(selection.applying(to: draft) == original)
    }

    @Test("Editing an autofill explicitly transfers ownership, even when the text is unchanged",
          arguments: ["My lunch recipient", "Morningside Canteen"])
    func editsToAutofillArePreserved(recipient: String) {
        var draft = ExpenseEditingDraft.empty()
        var selection = ExpensePlaceSelection()
        selection.selectVenue(id: "mc-canteen")
        draft.acceptPlaceSelection(selection)
        draft.setRecipient(recipient)
        #expect(draft.recipientSource == .userEntered)
        selection.selectVenue(id: "shho-cafe")
        draft.acceptPlaceSelection(selection)
        #expect(draft.merchant == recipient)
        selection.clear()
        draft.acceptPlaceSelection(selection)
        #expect(draft.merchant == recipient)
    }

    @Test("Custom Uniqlo and Central remain independent of current GPS")
    func customRecipientAndAreaIgnoreCurrentLocation() {
        var draft = ExpenseEditingDraft.empty()
        draft.setRecipient("Uniqlo")
        let original = draft
        var picker = ExpensePlacePickerState(selection: ExpensePlaceSelection())
        picker.query = "  Central  "
        picker.useCustomPlace()
        draft.acceptPlaceSelection(picker.selection)
        let selected = picker.selection
        picker.requestNearby()
        picker.receiveNearby(latitude: 22.3193, longitude: 114.1694, accuracy: 10)
        #expect(picker.nearbyGroups.isEmpty)
        #expect(picker.campusGroups.contains(.mc))
        #expect(draft == original)
        #expect(picker.selection == selected)
        picker.receiveNearby(latitude: 22.41853, longitude: 114.21031, accuracy: 0)
        #expect(picker.selection == selected)
        #expect(draft == original)
        #expect(selected.applying(to: draft).merchant == "Uniqlo · Place: Central")
    }

    @Test("Cancelling a browse or search leaves generated recipient and the full draft unchanged")
    func cancellingBrowseLeavesDraftUnchanged() {
        var draft = ExpenseEditingDraft.empty()
        draft.amountInput = "16.20"
        var selection = ExpensePlaceSelection()
        selection.selectVenue(id: "mc-canteen")
        draft.acceptPlaceSelection(selection)
        let original = draft
        let originalSelection = selection
        var picker = ExpensePlacePickerState(selection: selection)
        _ = picker.venues(in: .shho)
        picker.query = "YIA"
        picker.requestNearby()
        picker.receiveNearby(latitude: nil, longitude: nil, accuracy: nil)
        // Cancel never invokes acceptPlaceSelection.
        #expect(draft == original)
        #expect(selection == originalSelection)
    }

    @Test("Missing location leaves browsing, search and manual recipient entry usable")
    func allPathsSurviveMissingLocation() throws {
        var picker = ExpensePlacePickerState(selection: ExpensePlaceSelection())
        let groups = picker.campusGroups
        picker.requestNearby()
        picker.receiveNearby(latitude: nil, longitude: nil, accuracy: nil)
        #expect(picker.campusGroups == groups)
        #expect(!picker.venues(in: .cc).isEmpty)
        #expect(picker.nearbyMessage != nil)
        picker.query = "SHHO"
        let venue = try #require(picker.searchResults.first)
        picker.selection.selectVenue(id: venue.id)
        var draft = ExpenseEditingDraft.empty()
        draft.acceptPlaceSelection(picker.selection)
        #expect(draft.merchant == venue.manualSelectionName)
        draft.setRecipient("Uniqlo")
        picker.query = "Central"
        picker.useCustomPlace()
        draft.acceptPlaceSelection(picker.selection)
        #expect(draft.merchant == "Uniqlo")
        #expect(picker.selection.place == "Central")
    }

    @Test("Saving and reopening shows the venue once and never guesses persisted recipient ownership")
    func savedVenueDisplayAndConservativeReopening() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(container: fixture.container)
        var draft = try #require(try repository.loadExpense(id: fixture.expense.notificationID))
        draft.setRecipient("")
        var selection = ExpensePlaceSelection()
        selection.selectVenue(id: "mc-canteen")
        draft.acceptPlaceSelection(selection)
        let session = ExpenseEditingSession(draft: selection.applying(to: draft), repository: repository)
        #expect(session.save())
        var reopened = try #require(try repository.loadExpense(id: draft.notificationID))
        #expect(reopened.recipientSource == .userEntered)
        #expect(ExpensePlaceAnnotation.displayText(in: reopened.merchant) == "Morningside Canteen")
        #expect(ExpensePlaceAnnotation.place(in: reopened.merchant) == "Morningside Canteen")
        reopened.merchant = ExpensePlaceAnnotation.merchant(in: reopened.merchant)
        #expect(reopened.merchant == "Morningside Canteen")
        selection.selectVenue(id: "shho-cafe")
        reopened.acceptPlaceSelection(selection)
        #expect(reopened.merchant == "Morningside Canteen")
        #expect(ExpensePlaceAnnotation.displayText(in: selection.applying(to: reopened).merchant)
                == "Morningside Canteen · SHHO Café")
    }

    @Test("Switching an unedited generated recipient to a custom area clears only that recipient")
    func generatedRecipientToCustomArea() {
        var draft = ExpenseEditingDraft.empty()
        var selection = ExpensePlaceSelection()
        selection.selectVenue(id: "mc-cafe")
        draft.acceptPlaceSelection(selection)
        selection.enterManualPlace("Central")
        draft.acceptPlaceSelection(selection)
        #expect(draft.merchant.isEmpty)
        #expect(draft.recipientSource == .userEntered)
        #expect(selection.place == "Central")
        #expect(!selection.canSave(merchant: draft.merchant))
        draft.setRecipient("Uniqlo")
        #expect(selection.applying(to: draft).merchant == "Uniqlo · Place: Central")
    }

    @Test("Display deduplication preserves distinct custom recipients and annotations")
    func recipientAndPlaceDisplay() {
        #expect(ExpensePlaceAnnotation.displayText(in: "Uniqlo · Place: Central") == "Uniqlo · Central")
        #expect(ExpensePlaceAnnotation.displayText(in: "Place: Central") == "Central")
        #expect(ExpensePlaceAnnotation.displayText(in: "Uniqlo") == "Uniqlo")
        #expect(ExpensePlaceAnnotation.displayText(in: "FOTD · Place: MC — Canteen") == "FOTD · Morningside Canteen")
        // Octopus names no one, so the place is the name.
        #expect(ExpensePlaceAnnotation.displayText(in: "Octopus purchase · Place: MC — Laundry")
                == "Morningside College · Laundry")
        #expect(ExpensePlaceAnnotation.displayText(in: "Octopus purchase · Place: MC — Canteen") == "Morningside Canteen")
        #expect(ExpensePlaceAnnotation.displayText(in: "Octopus purchase") == "Octopus purchase")
    }
}
