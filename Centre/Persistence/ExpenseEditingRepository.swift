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

        return ExpenseEditingDraft(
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
