import Foundation
import SwiftData
import Testing
import UserNotifications
@testable import Centre

@Suite("Beta version presentation")
@MainActor
struct CentreVersionTests {
    @Test("Version uses bundle metadata and preserves numeric values")
    func bundleVersion() {
        #expect(CentreVersion.description(info: [
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "42"
        ]) == "1.0 (42)")
    }

    @Test("Missing or invalid metadata has an explicit fallback")
    func missingVersion() {
        #expect(CentreVersion.description(info: [:]) == "Unknown (Unknown)")
        #expect(CentreVersion.description(info: [
            "CFBundleShortVersionString": 1,
            "CFBundleVersion": 2
        ]) == "Unknown (Unknown)")
    }
}

@Suite("Payment setup")
@MainActor
struct PaymentSetupTests {
    @Test("Notification permission prompts only while undecided")
    func notificationPermissionState() {
        let undecided = PaymentNotificationPermissionState(
            status: .notDetermined
        )
        let denied = PaymentNotificationPermissionState(status: .denied)
        let allowed = PaymentNotificationPermissionState(status: .authorized)

        #expect(undecided.canRequest)
        #expect(!undecided.shouldOpenSettings)
        #expect(!denied.canRequest)
        #expect(denied.shouldOpenSettings)
        #expect(allowed == .enabled)
        #expect(!allowed.canRequest)
    }
}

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
    }
}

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
        #expect(selection.venue?.services == [.airConditioning, .laundry])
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

@Suite("Grocery categories at card expense creation")
@MainActor
struct GroceryCardRecordingTests {
    @Test("Approved recording and pending approval use the same category without rewriting parser snapshots",
          arguments: ["ParknShop", "Park n Shops", "Fusion", "Kmart", "7-Eleven", "Circle K", "Uniqlo"])
    func cardCreationCategories(merchant: String) throws {
        // Synthetic notifications use the parser's existing title/subtitle/HK$ body
        // shape. They are not evidence of a live bank notification format.
        for alreadyApproved in [true, false] {
            let fixture = try CardApprovalFixture(includeEvent: false)
            fixture.source.recordingEnabled = alreadyApproved
            fixture.source.hasEverEnabledRecording = alreadyApproved
            try fixture.context.save()
            let subtitle = " \t\(merchant) \n"
            let parsed = try #require(CardNotificationParser.parse(
                title: fixture.source.notificationLabel,
                subtitle: subtitle,
                body: "HK$25.80",
                date: fixture.paymentDate,
                paymentMethod: "Credit card"
            ))
            #expect(parsed.merchant == merchant)
            #expect(parsed.category == "Needs details")

            _ = try PaymentImportService.record(
                title: fixture.source.notificationLabel,
                subtitle: subtitle,
                body: "HK$25.80",
                date: fixture.paymentDate,
                source: "synthetic-test",
                context: fixture.context
            )

            var candidate: CardApprovalCandidate?
            if !alreadyApproved {
                #expect(try fixture.context.fetch(FetchDescriptor<CentreExpense>()).isEmpty)
                let events = try fixture.context.fetch(FetchDescriptor<PaymentImportEvent>())
                let waiting = try #require(events.first)
                #expect(waiting.parsedCategory == "Needs details")
                #expect(waiting.parsedMerchant == merchant)
                let reviewed = PaymentImportService.approvalCandidate(
                    for: fixture.source,
                    waitingEvents: events
                )
                candidate = reviewed
                #expect(reviewed.payment?.category == "Needs details")
                #expect(try PaymentImportService.approve(reviewed, container: fixture.container) == .recorded)
            }

            let observer = ModelContext(fixture.container)
            let expenses = try observer.fetch(FetchDescriptor<CentreExpense>())
            let expense = try #require(expenses.first)
            #expect(expenses.count == 1)
            #expect(expense.merchant == merchant)
            #expect(expense.category == (merchant == "Uniqlo" ? "Needs details" : "Groceries"))
            #expect(expense.amountInCents == 2580)
            #expect(expense.paymentMethod == "Credit card")
            #expect(expense.date == fixture.paymentDate)
            #expect(expense.latitude == nil)
            #expect(expense.longitude == nil)

            // A later explicit edit must survive both notification replay and approval replay.
            expense.category = "Health"
            try observer.save()
            _ = try PaymentImportService.record(
                title: fixture.source.notificationLabel,
                subtitle: subtitle,
                body: "HK$25.80",
                date: fixture.paymentDate,
                context: ModelContext(fixture.container)
            )
            if let candidate {
                #expect(try PaymentImportService.approve(candidate, container: fixture.container) == .alreadyRecorded)
            }
            let final = try ModelContext(fixture.container).fetch(FetchDescriptor<CentreExpense>())
            #expect(final.count == 1)
            #expect(final.first?.category == "Health")
        }
    }

    @Test("Grocery classification cannot bypass a stale pending-payment confirmation")
    func staleGroceryCandidateStillRequiresReview() throws {
        let fixture = try CardApprovalFixture()
        fixture.event.parsedMerchant = "ParknShop"
        try fixture.context.save()
        let reviewed = fixture.candidate
        fixture.event.parsedMerchant = "Fusion"
        try fixture.context.save()
        let result = try PaymentImportService.approve(reviewed, container: fixture.container)
        guard case .requiresReconfirmation(let refreshed) = result else {
            Issue.record("Expected a changed merchant to require another explicit confirmation")
            return
        }
        #expect(refreshed.payment?.merchant == "Fusion")
        #expect(refreshed.payment?.category == "Food")
        #expect(try ModelContext(fixture.container).fetch(FetchDescriptor<CentreExpense>()).isEmpty)
        #expect(try PaymentImportService.approve(refreshed, container: fixture.container) == .recorded)
        let saved = try ModelContext(fixture.container).fetch(FetchDescriptor<CentreExpense>())
        #expect(saved.first?.category == "Groceries")
    }

    @Test("Legacy duplicate approval links an existing expense without rewriting its category")
    func groceryLegacyDuplicatePreservesCategory() throws {
        let fixture = try CardApprovalFixture()
        fixture.event.parsedMerchant = "ParknShop"
        let existing = CentreExpense(
            amountInCents: 2580,
            merchant: "ParknShop",
            category: "Shopping",
            paymentMethod: "Credit card",
            date: fixture.paymentDate
        )
        existing.notificationID = fixture.event.fingerprint
        fixture.context.insert(existing)
        try fixture.context.save()
        #expect(try PaymentImportService.approve(fixture.candidate, container: fixture.container) == .alreadyRecorded)
        let saved = try ModelContext(fixture.container).fetch(FetchDescriptor<CentreExpense>())
        #expect(saved.count == 1)
        #expect(saved.first?.category == "Shopping")
    }

    @Test("Octopus purchase, train and ignored-journey paths retain their existing behavior")
    func octopusRecordingIsUnchanged() throws {
        let fixture = try CardApprovalFixture(includeEvent: false)
        let cases: [(subtitle: String, category: String?)] = [
            ("HK$25.80 Purchase", "Needs details"),
            ("HK$12.50 for Train", "Transport"),
            ("Trip in Progress", nil)
        ]
        for (index, item) in cases.enumerated() {
            _ = try PaymentImportService.record(
                title: "Octopus",
                subtitle: item.subtitle,
                body: "ParknShop",
                date: fixture.paymentDate.addingTimeInterval(Double(index)),
                context: fixture.context
            )
        }
        let expenses = try fixture.context.fetch(FetchDescriptor<CentreExpense>())
        #expect(expenses.count == 2)
        #expect(Set(expenses.map(\.category)) == Set(["Needs details", "Transport"]))
        #expect(expenses.allSatisfy { $0.paymentMethod == "Octopus" })
        let events = try fixture.context.fetch(FetchDescriptor<PaymentImportEvent>())
        #expect(events.filter { $0.status == "ignored" }.count == 1)
    }
}

@Suite("Expense category tiles")
@MainActor
struct ExpenseCategoryTileTests {
    @Test("Tile data always exposes every canonical category in its stable order")
    func allCategoryTiles() {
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

    @Test("Explicit tile choices become user-owned, including the already selected category",
          arguments: ["Groceries", "Food", "Other"])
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

    @Test("A saved tile-selected category reopens unchanged and remains user-owned")
    func savedTileCategory() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(container: fixture.container)
        var draft = try #require(try repository.loadExpense(id: fixture.expense.notificationID))
        draft.setCategory("Bills")
        let session = ExpenseEditingSession(draft: draft, repository: repository)
        #expect(session.save())
        var reopened = try #require(try repository.loadExpense(id: draft.notificationID))
        #expect(reopened.category == "Bills")
        #expect(reopened.categorySource == .userEntered)
        reopened.setRecipient("Fusion")
        let tiles = ExpenseCategoryTiles(
            selectedCategory: reopened.category,
            suggestedCategories: ["Food"],
            onSelect: { _ in }
        )
        #expect(tiles.selectedCategory == "Bills")
        #expect(tiles.categories == CentreOptions.categories)
    }
}

@Suite("Expense editing")
@MainActor
struct ExpenseEditingTests {
    @Test("Loading an existing expense returns its editing draft")
    func loadingReturnsExpectedDraft() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(
            container: fixture.container
        )

        let draft = try #require(
            try repository.loadExpense(id: fixture.expense.notificationID)
        )

        #expect(draft.notificationID == fixture.expense.notificationID)
        #expect(draft.amountInCents == 1234)
        #expect(draft.amountInput == "12.34")
        #expect(draft.merchant == "Original Merchant")
        #expect(draft.category == "Food")
        #expect(draft.paymentMethod == "Octopus")
        #expect(draft.date == fixture.date)
    }

    @Test("Updating preserves expense identity and record count")
    func updatePreservesIdentityAndCount() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(
            container: fixture.container
        )
        var draft = try #require(
            try repository.loadExpense(id: fixture.expense.notificationID)
        )
        draft.amountInCents = 2345
        draft.amountInput = "23.45"
        draft.merchant = "Updated Merchant"

        try repository.updateExpense(draft)

        let expenses = try fixture.appContext.fetch(
            FetchDescriptor<CentreExpense>()
        )
        #expect(expenses.count == 1)
        #expect(expenses.first?.notificationID == fixture.expense.notificationID)
        #expect(expenses.first?.amountInCents == 2345)
        #expect(expenses.first?.merchant == "Updated Merchant")
    }

    @Test("Updating editable fields preserves unrelated persisted fields")
    func updatePreservesUnrelatedFields() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(
            container: fixture.container
        )
        var draft = try #require(
            try repository.loadExpense(id: fixture.expense.notificationID)
        )
        draft.amountInCents = 999
        draft.amountInput = "9.99"
        draft.merchant = "Changed"
        draft.category = "Shopping"
        draft.paymentMethod = "Credit card"
        draft.date = Date(timeIntervalSince1970: 1_800_000_000)

        try repository.updateExpense(draft)

        let saved = try #require(
            fixture.appContext.fetch(
                FetchDescriptor<CentreExpense>()
            ).first
        )
        #expect(saved.notificationID == fixture.expense.notificationID)
        #expect(saved.latitude == 22.4189)
        #expect(saved.longitude == 114.2104)
        #expect(saved.locationAccuracy == 7.5)
        #expect(saved.locationCapturedAt == fixture.locationCapturedAt)
    }

    @Test("Loading an unknown expense returns nil")
    func loadingUnknownIDReturnsNil() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(
            container: fixture.container
        )

        #expect(try repository.loadExpense(id: "missing-expense") == nil)
    }

    @Test("Updating an unknown expense throws without inserting")
    func updatingUnknownIDThrowsWithoutInsert() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(
            container: fixture.container
        )
        let unknownDraft = ExpenseEditingDraft(
            notificationID: "missing-expense",
            amountInCents: 500,
            amountInput: "5.00",
            merchant: "Unknown",
            category: "Food",
            paymentMethod: "Octopus",
            date: fixture.date
        )

        #expect(throws: ExpenseEditingRepositoryError.expenseNotFound) {
            try repository.updateExpense(unknownDraft)
        }
        #expect(try fixture.appContext.fetch(
            FetchDescriptor<CentreExpense>()
        ).count == 1)
    }

    @Test("A long-lived repository sees app-context changes and deletions")
    func longLivedContextRefreshesAfterExternalChanges() throws {
        let fixture = try RepositoryFixture()
        let repository = LocalExpenseEditingRepository(
            container: fixture.container
        )
        _ = try #require(
            try repository.loadExpense(id: fixture.expense.notificationID)
        )

        let id = fixture.expense.notificationID
        var descriptor = FetchDescriptor<CentreExpense>(
            predicate: #Predicate { expense in
                expense.notificationID == id
            }
        )
        descriptor.fetchLimit = 1
        let appExpense = try #require(
            try fixture.appContext.fetch(descriptor).first
        )
        appExpense.amountInCents = 8765
        appExpense.merchant = "Changed Outside Repository"
        try fixture.appContext.save()

        let reloaded = try #require(try repository.loadExpense(id: id))
        #expect(reloaded.amountInCents == 8765)
        #expect(reloaded.merchant == "Changed Outside Repository")

        fixture.appContext.delete(appExpense)
        try fixture.appContext.save()

        #expect(try repository.loadExpense(id: id) == nil)
    }

    @Test("Cancel completes without updating the repository")
    func cancelDoesNotWrite() {
        let repository = ControlledExpenseEditingRepository(
            draft: Self.sampleDraft()
        )
        let session = ExpenseEditingSession(
            draft: Self.sampleDraft(),
            repository: repository
        )

        session.cancel()

        #expect(repository.updateAttempts.isEmpty)
        #expect(session.shouldDismiss)
    }

    @Test("Save failure retains the draft and does not finish editing")
    func failedSaveRetainsDraft() {
        var draft = Self.sampleDraft()
        draft.merchant = "Draft Merchant"
        let repository = ControlledExpenseEditingRepository(
            draft: draft,
            failuresRemaining: 1
        )
        let session = ExpenseEditingSession(
            draft: draft,
            repository: repository
        )

        let saved = session.save()

        #expect(!saved)
        #expect(!session.shouldDismiss)
        #expect(session.draft == draft)
        #expect(session.errorMessage == ControlledRepositoryError.saveFailed.localizedDescription)
        #expect(repository.updateAttempts == [draft])
    }

    @Test("Retry sends the current draft after an earlier failure")
    func retrySendsCurrentDraft() {
        var draft = Self.sampleDraft()
        let repository = ControlledExpenseEditingRepository(
            draft: draft,
            failuresRemaining: 1
        )
        let session = ExpenseEditingSession(
            draft: draft,
            repository: repository
        )

        #expect(!session.save())
        draft.merchant = "Corrected Merchant"
        draft.category = "Shopping"
        session.replaceDraft(draft)

        #expect(session.save())
        #expect(session.shouldDismiss)
        #expect(repository.updateAttempts.count == 2)
        #expect(repository.updateAttempts.last == draft)
    }

    @Test("Approval records the displayed payment and preserves its details")
    func approvalRecordsWaitingPayment() throws {
        let fixture = try CardApprovalFixture()
        let candidate = fixture.candidate

        let result = try PaymentImportService.approve(
            candidate,
            container: fixture.container
        )

        #expect(result == .recorded)
        let expenses = try fixture.context.fetch(
            FetchDescriptor<CentreExpense>()
        )
        let expense = try #require(expenses.first)
        #expect(expenses.count == 1)
        #expect(expense.amountInCents == 2580)
        #expect(expense.merchant == "Campus Cafe")
        #expect(expense.category == "Food")
        #expect(expense.paymentMethod == "Credit card")
        #expect(expense.date == fixture.paymentDate)
        #expect(expense.latitude == 22.4189)
        #expect(expense.longitude == 114.2104)
        #expect(expense.locationAccuracy == 8)
        #expect(expense.locationCapturedAt == fixture.locationCapturedAt)

        let savedEvent = try #require(
            try fixture.context.fetch(
                FetchDescriptor<PaymentImportEvent>()
            ).first
        )
        #expect(savedEvent.id == fixture.event.id)
        #expect(savedEvent.status == "recorded")
        #expect(savedEvent.linkedExpenseID == expense.notificationID)
        let savedSource = try fixture.fetchSource()
        #expect(savedSource.pendingPaymentEventID == nil)
        #expect(savedSource.recordingEnabled)
    }

    @Test("Not now cancels without calling the approval operation")
    func cancellingApprovalDoesNotWrite() throws {
        let fixture = try CardApprovalFixture()
        let operation = ControlledCardApprovalOperation()
        let session = CardApprovalSession(approve: operation.approve)
        session.begin(fixture.candidate)

        session.cancel()

        #expect(!session.isPresented)
        #expect(session.candidate == nil)
        #expect(operation.attempts.isEmpty)
        let savedSource = try fixture.fetchSource()
        #expect(!savedSource.recordingEnabled)
        #expect(fixture.event.status == "awaitingSourceApproval")
        #expect(try fixture.context.fetch(
            FetchDescriptor<CentreExpense>()
        ).isEmpty)
    }

    @Test("Repeated approval is idempotent")
    func duplicateApprovalDoesNotInsertExpense() throws {
        let fixture = try CardApprovalFixture()

        #expect(try PaymentImportService.approve(
            fixture.candidate,
            container: fixture.container
        ) == .recorded)
        #expect(try PaymentImportService.approve(
            fixture.candidate,
            container: fixture.container
        ) == .alreadyRecorded)
        #expect(try fixture.context.fetch(
            FetchDescriptor<CentreExpense>()
        ).count == 1)
    }

    @Test("A superseded payment refreshes the candidate without recording")
    func supersededPaymentRequiresReconfirmation() throws {
        let fixture = try CardApprovalFixture()
        let oldCandidate = fixture.candidate
        let replacement = fixture.makeEvent(
            id: "replacement-event",
            fingerprint: "replacement-fingerprint",
            amount: 4100,
            merchant: "Bookshop"
        )
        fixture.event.status = "superseded"
        fixture.event.parsedAmountInCents = nil
        fixture.event.parsedCurrencyCode = nil
        fixture.event.parsedMerchant = nil
        fixture.event.parsedCategory = nil
        fixture.event.parsedPaymentMethod = nil
        fixture.context.insert(replacement)
        fixture.source.pendingPaymentEventID = replacement.id
        try fixture.context.save()

        let result = try PaymentImportService.approve(
            oldCandidate,
            container: fixture.container
        )

        guard case .requiresReconfirmation(let refreshed) = result else {
            Issue.record("Expected the replacement payment to require confirmation")
            return
        }
        #expect(refreshed.expectedPendingEventID == replacement.id)
        #expect(refreshed.payment?.merchant == "Bookshop")
        #expect(!fixture.source.recordingEnabled)
        #expect(fixture.event.status == "superseded")
        #expect(try fixture.context.fetch(
            FetchDescriptor<CentreExpense>()
        ).isEmpty)
    }

    @Test("A missing pending event enables future recording only")
    func missingPendingEventDoesNotCreateExpense() throws {
        let fixture = try CardApprovalFixture(includeEvent: false)
        fixture.source.pendingPaymentEventID = "missing-event"
        try fixture.context.save()
        let candidate = PaymentImportService.approvalCandidate(
            for: fixture.source,
            waitingEvents: []
        )

        #expect(try PaymentImportService.approve(
            candidate,
            container: fixture.container
        ) == .futureOnly)
        let savedSource = try fixture.fetchSource()
        #expect(savedSource.recordingEnabled)
        #expect(savedSource.pendingPaymentEventID == nil)
        #expect(try fixture.context.fetch(
            FetchDescriptor<CentreExpense>()
        ).isEmpty)
    }

    @Test("Restoring a removed card never backfills a discarded payment")
    func restorationDoesNotBackfill() throws {
        let fixture = try CardApprovalFixture(removed: true)
        fixture.event.status = "ignored"
        fixture.event.parsedAmountInCents = nil
        fixture.event.parsedMerchant = nil
        fixture.source.pendingPaymentEventID = nil
        try fixture.context.save()
        let candidate = fixture.candidate

        #expect(candidate.payment == nil)
        #expect(try PaymentImportService.approve(
            candidate,
            container: fixture.container
        ) == .futureOnly)
        let savedSource = try fixture.fetchSource()
        #expect(!savedSource.isRemoved)
        #expect(savedSource.recordingEnabled)
        #expect(savedSource.pendingPaymentEventID == nil)
        #expect(fixture.event.status == "ignored")
        #expect(try fixture.context.fetch(
            FetchDescriptor<CentreExpense>()
        ).isEmpty)
    }

    @Test("Failed approval keeps the candidate so retry uses it")
    func failedApprovalCanRetry() {
        let candidate = CardApprovalCandidate(
            sourceID: "card-id",
            sourceLabel: "Test Bank",
            expectedPendingEventID: "event-id",
            payment: nil,
            isRemoved: false
        )
        let operation = ControlledCardApprovalOperation(failuresRemaining: 1)
        let session = CardApprovalSession(approve: operation.approve)
        session.begin(candidate)

        #expect(session.confirm() == .failed("Controlled card approval failure."))
        #expect(session.isPresented)
        #expect(session.candidate == candidate)
        #expect(session.confirm() == .completed)
        #expect(operation.attempts == [candidate, candidate])
        #expect(!session.isPresented)
    }

    private static func sampleDraft() -> ExpenseEditingDraft {
        ExpenseEditingDraft(
            notificationID: "expense-for-editor-tests",
            amountInCents: 1200,
            amountInput: "12.00",
            merchant: "Sample Merchant",
            category: "Food",
            paymentMethod: "Octopus",
            date: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }
}

@MainActor
private final class CardApprovalFixture {
    let container: ModelContainer
    let context: ModelContext
    let source: PaymentSourceSettings
    let event: PaymentImportEvent
    let paymentDate = Date(timeIntervalSince1970: 1_700_000_000)
    let locationCapturedAt = Date(timeIntervalSince1970: 1_700_000_025)

    init(includeEvent: Bool = true, removed: Bool = false) throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(
            for: CentreExpense.self,
            PaymentImportEvent.self,
            PaymentSourceSettings.self,
            configurations: configuration
        )
        context = ModelContext(container)
        source = PaymentSourceSettings(
            notificationLabel: "Test Bank",
            paymentType: "Credit card"
        )
        source.id = "test-card-id"
        source.discoveryNotificationAttempted = true
        source.isRemoved = removed
        context.insert(source)
        event = Self.makeEvent(
            id: "waiting-event",
            fingerprint: "waiting-fingerprint",
            amount: 2580,
            merchant: "Campus Cafe",
            sourceNormalizedLabel: source.normalizedLabel,
            paymentDate: paymentDate,
            locationCapturedAt: locationCapturedAt
        )
        if includeEvent {
            context.insert(event)
            source.pendingPaymentEventID = event.id
        }
        try context.save()
    }

    var candidate: CardApprovalCandidate {
        PaymentImportService.approvalCandidate(
            for: source,
            waitingEvents: [event]
        )
    }

    func fetchSource() throws -> PaymentSourceSettings {
        let sourceID = source.id
        let observer = ModelContext(container)
        var request = FetchDescriptor<PaymentSourceSettings>(
            predicate: #Predicate { source in source.id == sourceID }
        )
        request.fetchLimit = 1
        return try #require(try observer.fetch(request).first)
    }

    func makeEvent(
        id: String,
        fingerprint: String,
        amount: Int,
        merchant: String
    ) -> PaymentImportEvent {
        Self.makeEvent(
            id: id,
            fingerprint: fingerprint,
            amount: amount,
            merchant: merchant,
            sourceNormalizedLabel: source.normalizedLabel,
            paymentDate: paymentDate,
            locationCapturedAt: locationCapturedAt
        )
    }

    private static func makeEvent(
        id: String,
        fingerprint: String,
        amount: Int,
        merchant: String,
        sourceNormalizedLabel: String,
        paymentDate: Date,
        locationCapturedAt: Date
    ) -> PaymentImportEvent {
        let event = PaymentImportEvent(
            fingerprint: fingerprint,
            notificationDate: paymentDate,
            source: "walletAutomation"
        )
        event.id = id
        event.status = "awaitingSourceApproval"
        event.parserID = "card.hkd.title-subtitle-amount.v1"
        event.paymentSourceNormalizedLabel = sourceNormalizedLabel
        event.parsedAmountInCents = amount
        event.parsedCurrencyCode = "HKD"
        event.parsedMerchant = merchant
        event.parsedCategory = "Food"
        event.parsedPaymentMethod = "Credit card"
        event.parsedLatitude = 22.4189
        event.parsedLongitude = 114.2104
        event.parsedLocationAccuracy = 8
        event.parsedLocationCapturedAt = locationCapturedAt
        return event
    }
}

@MainActor
private final class ControlledCardApprovalOperation {
    private(set) var attempts: [CardApprovalCandidate] = []
    var failuresRemaining: Int

    init(failuresRemaining: Int = 0) {
        self.failuresRemaining = failuresRemaining
    }

    func approve(_ candidate: CardApprovalCandidate) throws -> CardApprovalResult {
        attempts.append(candidate)
        if failuresRemaining > 0 {
            failuresRemaining -= 1
            throw ControlledCardApprovalError.failed
        }
        return .futureOnly
    }
}

private enum ControlledCardApprovalError: LocalizedError {
    case failed

    var errorDescription: String? {
        "Controlled card approval failure."
    }
}

@MainActor
private final class RepositoryFixture {
    let container: ModelContainer
    let appContext: ModelContext
    let expense: CentreExpense
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let locationCapturedAt = Date(timeIntervalSince1970: 1_700_000_100)

    init() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(
            for: CentreExpense.self,
            PaymentImportEvent.self,
            PaymentSourceSettings.self,
            configurations: configuration
        )
        appContext = ModelContext(container)

        expense = CentreExpense(
            amountInCents: 1234,
            merchant: "Original Merchant",
            category: "Food",
            paymentMethod: "Octopus",
            date: date
        )
        expense.notificationID = "expense-for-repository-tests"
        expense.latitude = 22.4189
        expense.longitude = 114.2104
        expense.locationAccuracy = 7.5
        expense.locationCapturedAt = locationCapturedAt
        appContext.insert(expense)
        try appContext.save()
    }
}

@MainActor
private final class ControlledExpenseEditingRepository:
    ExpenseEditingRepository {
    private(set) var draft: ExpenseEditingDraft
    private(set) var updateAttempts: [ExpenseEditingDraft] = []
    var failuresRemaining: Int

    init(
        draft: ExpenseEditingDraft,
        failuresRemaining: Int = 0
    ) {
        self.draft = draft
        self.failuresRemaining = failuresRemaining
    }

    func loadExpense(id: String) throws -> ExpenseEditingDraft? {
        draft.notificationID == id ? draft : nil
    }

    func updateExpense(_ draft: ExpenseEditingDraft) throws {
        updateAttempts.append(draft)

        if failuresRemaining > 0 {
            failuresRemaining -= 1
            throw ControlledRepositoryError.saveFailed
        }

        self.draft = draft
    }
}

private enum ControlledRepositoryError: LocalizedError {
    case saveFailed

    var errorDescription: String? {
        "Controlled repository save failure."
    }
}
