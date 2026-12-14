import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("Expense editing")
@MainActor
struct ExpenseEditingTests {
    @Test("Paid with lists FPS, PayMe, Alipay and WeChat Pay between Cash and Bank transfer")
    func paymentMethods() {
        #expect(CentreOptions.paymentMethods == [
            "Octopus", "Credit card", "Debit card", "Cash", "FPS", "PayMe", "Alipay", "WeChat Pay", "Bank transfer", "Other"
        ])
    }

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
