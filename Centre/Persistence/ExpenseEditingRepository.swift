import Foundation
import SwiftData

@MainActor
protocol ExpenseEditingRepository {
    func loadExpense(id: String) throws -> ExpenseEditingDraft?
    func updateExpense(_ draft: ExpenseEditingDraft) throws
}

@MainActor
final class LocalExpenseEditingRepository: ExpenseEditingRepository {
    private let context: ModelContext

    init(container: ModelContainer) {
        context = ModelContext(container)
        context.autosaveEnabled = false
    }

    func loadExpense(id: String) throws -> ExpenseEditingDraft? {
        var descriptor = FetchDescriptor<CentreExpense>(
            predicate: #Predicate { expense in
                expense.notificationID == id
            }
        )
        descriptor.fetchLimit = 1

        guard let expense = try context.fetch(descriptor).first else {
            return nil
        }

        var draft = ExpenseEditingDraft(
            notificationID: expense.notificationID,
            amountInCents: expense.amountInCents,
            amountInput: ExpenseEditingDraft.formattedAmount(
                expense.amountInCents
            ),
            merchant: expense.merchant,
            category: expense.category,
            paymentMethod: expense.paymentMethod,
            date: expense.date
        )
        if expense.isForeign, let code = expense.originalCurrency,
           let minor = expense.originalAmountMinor {
            draft.currencyCode = code
            draft.rateToHKD = expense.rateToHKD
            draft.amountInput = Money.editableText(minor, code)
        }
        return draft
    }

    func updateExpense(_ draft: ExpenseEditingDraft) throws {
        let expenseID = draft.notificationID
        var descriptor = FetchDescriptor<CentreExpense>(
            predicate: #Predicate { expense in
                expense.notificationID == expenseID
            }
        )
        descriptor.fetchLimit = 1

        guard let expense = try context.fetch(descriptor).first else {
            throw ExpenseEditingRepositoryError.expenseNotFound
        }

        expense.amountInCents = draft.amountInCents
        if draft.currencyCode == "HKD" {
            expense.originalAmountMinor = nil
            expense.originalCurrency = nil
            expense.rateToHKD = nil
        } else {
            expense.originalAmountMinor = Money.minorUnits(
                from: draft.amountInput, currency: draft.currencyCode
            )
            expense.originalCurrency = draft.currencyCode
            expense.rateToHKD = draft.rateToHKD
        }
        if ExpensePlaceAnnotation.place(in: expense.merchant) != ExpensePlaceAnnotation.place(in: draft.merchant) {
            expense.googlePlaceID = nil
        }
        expense.merchant = draft.merchant
        expense.category = draft.category
        expense.paymentMethod = draft.paymentMethod
        expense.date = draft.date

        do {
            try context.save()
        } catch {
            // This repository owns this context, so discarding its pending
            // changes cannot roll back edits made through the app context.
            context.rollback()
            throw error
        }
    }
}

enum ExpenseEditingRepositoryError: LocalizedError, Equatable {
    case expenseNotFound

    var errorDescription: String? {
        "This expense could not be found."
    }
}
