import SwiftUI
import SwiftData
import Foundation
import Combine
import CoreLocation

extension ExpenseEditor {
    func refreshRate() async {
        guard draft.currencyCode != "HKD" else {
            rate = nil
            rateFailed = false
            draft.rateToHKD = nil
            return
        }
        if !usedSavedRate, let saved = draft.rateToHKD {
            usedSavedRate = true
            rate = Decimal(saved)
            return
        }
        usedSavedRate = true
        rate = nil
        rateFailed = false
        do {
            let fetched = try await ExchangeRates.shared.rate(
                from: draft.currencyCode, to: "HKD", on: draft.date
            )
            guard !Task.isCancelled else { return }
            rate = fetched
            draft.rateToHKD = NSDecimalNumber(decimal: fetched).doubleValue
        } catch {
            guard !Task.isCancelled else { return }
            rateFailed = true
        }
    }

    func findNearbyBusiness() async {
        let manager = CLLocationManager()
        placeLocationProvider.requestLocation()
        // The current status is delivered immediately, including on repeated denials.
        // Permission can still be pending before the provider starts its request.
        for await _ in placeLocationProvider.$status.values {
            guard !Task.isCancelled, nearbyState == .searching else { return }
            switch manager.authorizationStatus {
            case .notDetermined:
                continue
            case .denied, .restricted:
                nearbyState = .denied
                return
            default:
                break
            }
            guard !placeLocationProvider.isRequesting else { continue }
            guard let location = placeLocationProvider.location else {
                nearbyState = .notFound
                return
            }
            let name = await NearbyBusinessLookup.nearestName(near: location)
            guard !Task.isCancelled, nearbyState == .searching else { return }
            if let name {
                draft.setRecipient(name)
                nearbyState = .idle
            } else {
                nearbyState = .notFound
            }
            return
        }
    }

    func loadDraftIfNeeded() {
        guard !expenseID.isEmpty, editingSession == nil else {
            return
        }

        guard let repository else {
            errorMessage = "Expense editing is unavailable."
            isLoading = false
            return
        }

        do {
            guard let loadedDraft = try repository.loadExpense(id: expenseID) else {
                errorMessage = "This expense could not be found."
                isLoading = false
                return
            }

            placeSelection = ExpensePlaceSelection(
                place: ExpensePlaceAnnotation.place(in: loadedDraft.merchant)
            )
            originalPlace = Self.selectedService(in: placeSelection)
            var editableDraft = loadedDraft
            editableDraft.merchant = ExpensePlaceAnnotation.merchant(
                in: loadedDraft.merchant
            )
            draft = editableDraft
            editingSession = ExpenseEditingSession(
                draft: editableDraft,
                repository: repository
            )
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    func saveExpense() {
        guard let cents = amountInCents,
              placeSelection.canSave(merchant: draft.merchant) else {
            return
        }

        var draftToSave = placeSelection.applying(to: draft)
        draftToSave.amountInCents = cents

        if expenseID.isEmpty {
            let newExpense = CentreExpense(
                amountInCents: cents,
                merchant: draftToSave.merchant,
                category: draftToSave.category,
                paymentMethod: draftToSave.paymentMethod,
                date: draftToSave.date
            )
            if draftToSave.currencyCode != "HKD",
               let minor = Money.minorUnits(from: draftToSave.amountInput, currency: draftToSave.currencyCode) {
                newExpense.originalAmountMinor = minor
                newExpense.originalCurrency = draftToSave.currencyCode
                newExpense.rateToHKD = draftToSave.rateToHKD
            }
            newExpense.notificationID = draft.notificationID
            context.insert(newExpense)

            do {
                try context.save()
                Self.learnFromSave(draftToSave, selection: placeSelection, original: nil)
                Self.learnTopUp(draftToSave)
                logManualCapture(draftToSave, amountInCents: cents, error: nil)
                dismiss()
            } catch {
                context.rollback()
                logManualCapture(draftToSave, amountInCents: cents, error: error)
                errorMessage = error.localizedDescription
            }

            return
        }

        guard let editingSession else {
            errorMessage = "Expense editing is unavailable."
            return
        }

        editingSession.replaceDraft(draftToSave)
        if editingSession.save() {
            draft = editingSession.draft
            Self.learnFromSave(draft, selection: placeSelection, original: originalPlace)
            Self.learnTopUp(draft)
            dismiss()
        } else {
            draft = editingSession.draft
            draft.merchant = ExpensePlaceAnnotation.merchant(
                in: editingSession.draft.merchant
            )
            errorMessage = editingSession.errorMessage
        }
    }

    nonisolated static func placeToLearn(
        original: CentrePlaceChoice?,
        saved: CentrePlaceChoice?
    ) -> CentrePlaceChoice? {
        saved == original ? nil : saved
    }

    // Teaches the card name only: the editor has no location to teach a spot.
    // Setting a payment to Top-up marks who it was paid to as your own
    // account; changing it to anything else unmarks them.
    static func learnTopUp(_ saved: ExpenseEditingDraft) {
        let merchant = ExpensePlaceAnnotation.merchant(in: saved.merchant)
        if saved.category == TopUpMerchants.category {
            TopUpPayees.remember(merchant)
        } else {
            TopUpPayees.forget(merchant)
        }
    }

    static func learnFromSave(
        _ saved: ExpenseEditingDraft,
        selection: ExpensePlaceSelection,
        original: CentrePlaceChoice?
    ) {
        guard let place = placeToLearn(original: original, saved: selectedService(in: selection)) else { return }
        let merchant = ExpensePlaceAnnotation.merchant(in: saved.merchant)
        guard saved.paymentMethod == "Credit card" || saved.paymentMethod == "Debit card",
              !ExpensePlaceAnnotation.isUnnamed(merchant),
              !CampusMerchantAliases.isOnline(merchant: merchant) else { return }
        LearnedPlaces.rememberMerchant(merchant: merchant, group: place.group, service: place.service)
    }

    static func selectedService(in selection: ExpensePlaceSelection) -> CentrePlaceChoice? {
        guard let place = selection.place else { return nil }
        // A classification from the detail screen reopens as "NA — Canteen".
        if let choice = ExpensePlaceAnnotation.choice(inPlace: place) {
            return choice
        }

        // Only the picker's display name survives reopening an expense.
        // Require an exact match and a single service to avoid guessing.
        let venue = selection.venue ?? CentrePlaceCatalog.places.first {
            place.hasPrefix($0.name) && $0.manualSelectionName == place
        }
        guard let venue, venue.services.count == 1, let service = venue.services.first else { return nil }
        return CentrePlaceChoice(group: venue.group, service: service)
    }

    private func logManualCapture(
        _ saved: ExpenseEditingDraft,
        amountInCents: Int,
        error: (any Error)?
    ) {
        guard CaptureLogFeature.isEnabled else { return }
        CaptureLogRecorder.log(
            CaptureLogRecorder.manualEntry(
                amountInCents: amountInCents,
                merchant: saved.merchant,
                category: saved.category,
                paymentMethod: saved.paymentMethod,
                date: saved.date,
                venue: placeSelection.venue,
                placeText: placeSelection.place,
                saveError: error,
                authorization: .current()
            )
        )
    }
}
