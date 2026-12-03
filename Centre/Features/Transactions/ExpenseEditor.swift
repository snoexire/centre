import SwiftUI
import SwiftData
import Foundation

// MARK: - Add / edit expense

struct ExpenseEditor: View {
    @Environment(\.modelContext)
    private var context
    @Environment(\.dismiss)
    private var dismiss
    @Environment(\.expenseEditingRepository)
    private var repository

    private let expenseID: String

    @State private var draft: ExpenseEditingDraft
    @State private var editingSession: ExpenseEditingSession?
    @State private var isLoading: Bool
    @State private var errorMessage: String?
    @State private var placeSelection = ExpensePlaceSelection()
    @State private var showingPlacePicker = false
    @State private var focusRecipientOnDismiss = false
    @State private var hasRequestedInitialAmountFocus = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case amount
        case recipient
        case place
    }
    @StateObject private var placeLocationTester = CentreLocationTester()

    init(expenseID: String? = nil) {
        self.expenseID = expenseID ?? ""
        _draft = State(initialValue: .empty())
        _isLoading = State(initialValue: expenseID != nil)
    }

    private var amountInCents: Int? {
        ExpenseEditingSession.amountInCents(from: draft.amountInput)
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Loading expense…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    expenseForm
                }
            }
            .navigationTitle(expenseID.isEmpty ? "Add expense" : "Edit expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        editingSession?.cancel()
                        dismiss()
                    }
                }

                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focusedField = nil
                    }
                    .accessibilityHint("Dismiss the keyboard without saving")
                }

                if !isLoading {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            saveExpense()
                        }
                        .disabled(
                            amountInCents == nil
                            || !placeSelection.canSave(merchant: draft.merchant)
                        )
                    }
                }
            }
            .alert(
                "Couldn't save expense",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { isPresented in
                        if !isPresented {
                            errorMessage = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .tint(.indigo)
        .task {
            loadDraftIfNeeded()
        }
        .sheet(isPresented: $showingPlacePicker, onDismiss: {
            if focusRecipientOnDismiss {
                focusedField = .recipient
                focusRecipientOnDismiss = false
            }
        }) {
            ExpensePlacePicker(
                selection: placeSelection,
                locationTester: placeLocationTester,
                onSelect: { selection in
                    draft.acceptPlaceSelection(selection)
                    placeSelection = selection
                },
                onEnterDetails: {
                    focusRecipientOnDismiss = true
                }
            )
        }
    }

    private var expenseForm: some View {
        Form {
            Section("Amount") {
                HStack {
                    Text("HK$")
                        .foregroundStyle(.secondary)

                    TextField("0.00", text: $draft.amountInput)
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .amount)
                        .accessibilityLabel("Amount in Hong Kong dollars")
                        .font(.title2)
                        .monospacedDigit()
                }
            }

            if !expenseID.isEmpty {
                Section("Change service") {
                    Button("Canteen") {
                        draft.setRecipient("Canteen")
                        draft.setCategory("Food")
                    }

                    Button("Laundry") {
                        draft.setRecipient("Laundry")
                        draft.setCategory("Bills")
                    }

                    Button("Air conditioning") {
                        draft.setRecipient("Air conditioning")
                        draft.setCategory("Bills")
                    }

                    Button("Vending machine") {
                        draft.setRecipient("Vending machine")
                        draft.setCategory("Food")
                    }
                }
            }

            Section("Details") {
                LabeledContent {
                    TextField(
                        "Name or business",
                        text: Binding(
                            get: { draft.merchant },
                            set: { draft.setRecipient($0) }
                        ),
                        axis: .vertical
                    )
                    .lineLimit(1...3)
                    .multilineTextAlignment(.trailing)
                    .focused($focusedField, equals: .recipient)
                    .accessibilityLabel("Paid to")
                    .textInputAutocapitalization(.words)
                } label: {
                    Text("Paid to")
                }

                Picker("Payment method", selection: $draft.paymentMethod) {
                    ForEach(CentreOptions.paymentMethods, id: \.self) { method in
                        Text(method)
                            .tag(method)
                    }
                }

                DatePicker(
                    "Date and time",
                    selection: $draft.date,
                    displayedComponents: [.date, .hourAndMinute]
                )
            }

            Section("Category") {
                ExpenseCategoryTiles(
                    selectedCategory: draft.category,
                    suggestedCategories: placeSelection.primaryCategories,
                    onSelect: { draft.setCategory($0) }
                )
            }

            placeSection
        }
        .scrollDismissesKeyboard(.never)
        .task {
            guard expenseID.isEmpty, !hasRequestedInitialAmountFocus else { return }
            // Consume the request before yielding, so presentation changes can
            // never retry it after the user has moved to another field or sheet.
            hasRequestedInitialAmountFocus = true
            await Task.yield()
            guard !Task.isCancelled, focusedField == nil, !showingPlacePicker else { return }
            focusedField = .amount
        }
    }

    private var placeSection: some View {
        Section {
            LabeledContent {
                TextField(
                    "e.g. Mong Kok",
                    text: Binding(
                        get: { placeSelection.input },
                        set: { value in
                            placeSelection.enterManualPlace(value)
                            draft.acceptPlaceSelection(placeSelection)
                        }
                    ),
                    axis: .vertical
                )
                .lineLimit(1...3)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.words)
                .focused($focusedField, equals: .place)
                .accessibilityLabel("Place, optional")
            } label: {
                VStack(alignment: .leading) {
                    Text("Place")
                    Text("Optional")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Button("Paid at CUHK") {
                focusedField = nil
                showingPlacePicker = true
            }

            if placeSelection.place != nil {
                Button("Clear place", role: .destructive) {
                    placeSelection.clear()
                    draft.acceptPlaceSelection(placeSelection)
                }
            }
        } footer: {
            if case .pickerVenue = draft.recipientSource {
                Text("Changing the venue updates Paid to. Clearing it clears the autofilled recipient.")
            } else {
                Text("Enter Paid to or choose a CUHK venue to save. Place is optional.")
            }
        }
    }

    private func loadDraftIfNeeded() {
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

    private func saveExpense() {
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
            newExpense.notificationID = draft.notificationID
            context.insert(newExpense)

            do {
                try context.save()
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
            dismiss()
        } else {
            draft = editingSession.draft
            draft.merchant = ExpensePlaceAnnotation.merchant(
                in: editingSession.draft.merchant
            )
            errorMessage = editingSession.errorMessage
        }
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
