import Foundation
import Observation

@MainActor
@Observable
final class ExpenseEditingSession {
    var draft: ExpenseEditingDraft
    private(set) var shouldDismiss = false
    private(set) var errorMessage: String?

    private let repository: any ExpenseEditingRepository

    init(
        draft: ExpenseEditingDraft,
        repository: any ExpenseEditingRepository
    ) {
        self.draft = draft
        self.repository = repository
    }

    func replaceDraft(_ draft: ExpenseEditingDraft) {
        self.draft = draft
    }

    func cancel() {
        shouldDismiss = true
    }

    @discardableResult
    func save() -> Bool {
        // In another currency the editor already worked out the HK$ estimate.
        let amountInCents: Int
        if draft.currencyCode == "HKD" {
            guard let parsed = Self.amountInCents(from: draft.amountInput) else {
                return false
            }
            amountInCents = parsed
        } else {
            guard Money.minorUnits(from: draft.amountInput, currency: draft.currencyCode) != nil,
                  draft.rateToHKD != nil, draft.amountInCents > 0 else {
                return false
            }
            amountInCents = draft.amountInCents
        }

        let merchant = draft.merchant.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !merchant.isEmpty else {
            return false
        }

        draft.amountInCents = amountInCents
        draft.merchant = merchant

        do {
            try repository.updateExpense(draft)
            errorMessage = nil
            shouldDismiss = true
            return true
        } catch {
            errorMessage = error.localizedDescription
            shouldDismiss = false
            return false
        }
    }

    static func amountInCents(from amount: String) -> Int? {
        let normalized = amount
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")

        guard normalized.range(
            of: #"^[0-9]+(?:\.[0-9]{0,2})?$"#,
            options: .regularExpression
        ) != nil,
        let decimal = Decimal(
            string: normalized,
            locale: Locale(identifier: "en_US_POSIX")
        ) else {
            return nil
        }

        let cents = decimal * 100

        guard cents > 0,
              cents <= Decimal(999_999_999) else {
            return nil
        }

        return NSDecimalNumber(decimal: cents).intValue
    }
}
