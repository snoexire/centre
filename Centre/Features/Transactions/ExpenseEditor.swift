import SwiftUI
import SwiftData
import Foundation

// MARK: - Add / edit expense

struct ExpenseEditor: View {
    @Environment(\.modelContext)
    var context
    @Environment(\.dismiss)
    var dismiss
    @Environment(\.expenseEditingRepository)
    var repository

    let expenseID: String

    @State var draft: ExpenseEditingDraft
    @State var editingSession: ExpenseEditingSession?
    @State var isLoading: Bool
    @State var errorMessage: String?
    @State var placeSelection = ExpensePlaceSelection()
    @State var originalPlace: CentrePlaceChoice?
    @State var showingPlacePicker = false
    @State private var focusRecipientOnDismiss = false
    @State private var hasRequestedInitialAmountFocus = false
    @State var rate: Decimal?
    @State var rateFailed = false
    @State var usedSavedRate = false
    @State var showingCurrencyPicker = false
    @State var showingAllPaymentMethods = false
    @FocusState var focusedField: Field?

    enum Field: Hashable {
        case amount
        case recipient
        case place
    }
    @StateObject var placeLocationProvider = CurrentLocationProvider()
    // The campus picker reuses its last fix. Keep business lookups separate.
    @StateObject private var campusLocationProvider = CurrentLocationProvider()
    @State var nearbyState: NearbyState = .idle

    nonisolated enum NearbyState: Equatable {
        case idle, searching, denied, notFound

        var message: String? {
            switch self {
            case .idle, .searching: nil
            case .denied: "Turn on Location for Centre in Settings to use Nearby."
            case .notFound: "Nothing found nearby. Type where you paid."
            }
        }
    }

    init(expenseID: String? = nil) {
        self.expenseID = expenseID ?? ""
        _draft = State(initialValue: .empty())
        _isLoading = State(initialValue: expenseID != nil)
    }

    // Numbers only: digits and one decimal point, with as many decimals as
    // the currency has (none for yen). A pasted "1,5" becomes "1.5".
    static func cleanAmount(_ text: String, decimals: Int) -> String {
        var result = ""
        var seenPoint = false
        var decimalCount = 0
        for character in text {
            if character.isASCII, character.isNumber {
                if seenPoint {
                    guard decimalCount < decimals else { continue }
                    decimalCount += 1
                }
                result.append(character)
            } else if character == "." || character == ",", !seenPoint {
                // A currency without decimals (yen) stops at the point: 12.59 becomes 12.
                if decimals == 0 { break }
                seenPoint = true
                result.append(".")
            }
        }
        return String(result.prefix(12))
    }

    // The HK$ amount: typed directly, or the estimate for another currency.
    var amountInCents: Int? {
        if draft.currencyCode == "HKD" {
            return ExpenseEditingSession.amountInCents(from: draft.amountInput)
        }
        guard let minor = Money.minorUnits(from: draft.amountInput, currency: draft.currencyCode),
              let rate = rateToHKD else { return nil }
        let cents = Money.convert(minor, from: draft.currencyCode, to: "HKD", rate: rate)
        return cents > 0 ? cents : nil
    }

    private var rateToHKD: Decimal? { rate }

    // The common methods first; the one already chosen always stays visible.
    static let commonPaymentMethods = ["Octopus", "Credit card", "Cash"]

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
                        .buttonStyle(.glassProminent)
                        .tint(.primary)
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
        .tint(.primary)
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
                locationProvider: campusLocationProvider,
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
        List {
            Section {
                amountHeader
                VStack(alignment: .leading, spacing: 6) {
                    recipientCard
                    if let message = nearbyState.message {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                    }
                }

                if !expenseID.isEmpty {
                    choices("What was it?") {
                        FlowLayout {
                            ForEach(CentrePlaceCatalog.quickServices(home: HomeCollege.current)) { service in
                                serviceChip(service.rawValue, category: service.category)
                            }
                        }
                    }
                }

                choices("Category") {
                    ExpenseCategoryTiles(
                        selectedCategory: draft.category,
                        suggestedCategories: placeSelection.primaryCategories,
                        onSelect: { draft.setCategory($0) }
                    )
                }

                choices("Paid with") {
                    FlowLayout {
                        ForEach(visiblePaymentMethods, id: \.self) { method in
                            CentreChip(title: method, isSelected: draft.paymentMethod == method) {
                                draft.paymentMethod = method
                            }
                        }
                        CentreChip(title: showingAllPaymentMethods ? "Less" : "More…", isSelected: false) {
                            showingAllPaymentMethods.toggle()
                        }
                        .accessibilityHint(showingAllPaymentMethods ? "Shows fewer payment methods" : "Shows all payment methods")
                    }
                }

                DatePicker("When", selection: $draft.date, displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.compact)
                    .padding(.leading, 8)
                    .centreCard(padding: 8)
            }
            .listRowInsets(EdgeInsets(top: 7, leading: 0, bottom: 7, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            placeSection
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(8)
        .contentMargins(.top, 0, for: .scrollContent)
        // Leave room for the floating keyboard toolbar below the Place footer.
        .contentMargins(.bottom, focusedField == nil ? nil : 72, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .background(Color.centreBackground)
        .scrollDismissesKeyboard(.never)
        .task(id: nearbyState) {
            if nearbyState == .searching {
                await findNearbyBusiness()
            }
        }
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
}
