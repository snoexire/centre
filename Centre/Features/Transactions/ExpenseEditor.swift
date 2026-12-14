import SwiftUI
import SwiftData
import Foundation
import Combine
import CoreLocation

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
    @State private var originalPlace: CentrePlaceChoice?
    @State private var showingPlacePicker = false
    @State private var focusRecipientOnDismiss = false
    @State private var hasRequestedInitialAmountFocus = false
    @State private var rate: Decimal?
    @State private var rateFailed = false
    @State private var usedSavedRate = false
    @State private var showingCurrencyPicker = false
    @State private var showingAllPaymentMethods = false
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case amount
        case recipient
        case place
    }
    @StateObject private var placeLocationProvider = CurrentLocationProvider()
    // The campus picker reuses its last fix. Keep business lookups separate.
    @StateObject private var campusLocationProvider = CurrentLocationProvider()
    @State private var nearbyState: NearbyState = .idle

    private nonisolated enum NearbyState: Equatable {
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
    private var amountInCents: Int? {
        if draft.currencyCode == "HKD" {
            return ExpenseEditingSession.amountInCents(from: draft.amountInput)
        }
        guard let minor = Money.minorUnits(from: draft.amountInput, currency: draft.currencyCode),
              let rate = rateToHKD else { return nil }
        let cents = Money.convert(minor, from: draft.currencyCode, to: "HKD", rate: rate)
        return cents > 0 ? cents : nil
    }

    private var rateToHKD: Decimal? { rate }

    // Looks up the day's rate when the currency or date changes. An expense
    // opened for editing keeps the rate it was saved with.
    private var rateKey: String {
        "\(draft.currencyCode)|\(Calendar.current.startOfDay(for: draft.date).timeIntervalSince1970)"
    }

    private func refreshRate() async {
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

    private var amountHeader: some View {
        VStack(spacing: 6) {
            amountRow
            currencyLine
        }
        .sheet(isPresented: $showingCurrencyPicker) {
            CurrencyPickerSheet(selected: draft.currencyCode) { code in
                draft.currencyCode = code
                draft.rateToHKD = nil
                usedSavedRate = true
            }
        }
        .task(id: rateKey) { await refreshRate() }
    }

    private var currencyLine: some View {
        HStack(spacing: 8) {
            Button {
                focusedField = nil
                showingCurrencyPicker = true
            } label: {
                HStack(spacing: 4) {
                    Text(draft.currencyCode)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.centreSmallSecondary)
            .accessibilityLabel("Currency, \(Money.name(draft.currencyCode))")
            .accessibilityHint("Choose another currency")

            if draft.currencyCode != "HKD" {
                if let cents = amountInCents {
                    Text("About \(hkd(cents))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else if rateFailed {
                    Text("Couldn't get today's rate. Check your connection.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                } else if rate == nil {
                    ProgressView().controlSize(.small)
                }
            }
        }
    }

    private var amountRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(Money.symbol(draft.currencyCode))
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            // Size the field to its digits so the currency and amount centre together.
            Text(draft.amountInput.isEmpty ? "0.00" : draft.amountInput)
                .hidden()
                .padding(.horizontal, 3)
                .overlay {
                    TextField(Money.fractionDigits(draft.currencyCode) == 0 ? "0" : "0.00", text: $draft.amountInput)
                        .multilineTextAlignment(.center)
                        .keyboardType(Money.fractionDigits(draft.currencyCode) == 0 ? .numberPad : .decimalPad)
                        .onChange(of: draft.amountInput) { _, new in
                            let cleaned = Self.cleanAmount(new, decimals: Money.fractionDigits(draft.currencyCode))
                            if cleaned != new { draft.amountInput = cleaned }
                        }
                        .onChange(of: draft.currencyCode) {
                            draft.amountInput = Self.cleanAmount(draft.amountInput, decimals: Money.fractionDigits(draft.currencyCode))
                        }
                        .focused($focusedField, equals: .amount)
                        .accessibilityLabel("Amount in \(Money.name(draft.currencyCode))")
                }
                .font(.system(size: 56, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.45)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { focusedField = .amount }
    }

    private var recipientCard: some View {
        HStack(spacing: 8) {
            TextField(
                "Who did you pay?",
                text: Binding(
                    get: { draft.merchant },
                    set: {
                        nearbyState = .idle
                        draft.setRecipient($0)
                    }
                ),
                axis: .vertical
            )
            .lineLimit(1...3)
            .focused($focusedField, equals: .recipient)
            .accessibilityLabel("Paid to")
            .textInputAutocapitalization(.words)
            .padding(.leading, 8)

            Button {
                focusedField = nil
                nearbyState = .searching
            } label: {
                HStack(spacing: 5) {
                    if nearbyState == .searching {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "mappin")
                            .accessibilityHidden(true)
                    }
                    Text("Nearby")
                }
            }
            .buttonStyle(.centreSmallSecondary)
            .fixedSize()
            .disabled(nearbyState == .searching)
            .accessibilityHint("Use the nearest business from Apple Maps to fill in Paid to")
        }
        .centreCard(padding: 8)
    }

    private func findNearbyBusiness() async {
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

    private func choices(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.bold())
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func serviceChip(_ name: String, category: String) -> some View {
        CentreChip(title: name, isSelected: draft.merchant == name) {
            nearbyState = .idle
            draft.setRecipient(name)
            draft.setCategory(category)
        }
    }

    private var paymentMethods: [String] {
        let methods = CentreOptions.paymentMethods
        return methods.contains(draft.paymentMethod) ? methods : [draft.paymentMethod] + methods
    }

    // The common methods first; the one already chosen always stays visible.
    static let commonPaymentMethods = ["Octopus", "Credit card", "Cash"]

    private var visiblePaymentMethods: [String] {
        if showingAllPaymentMethods { return paymentMethods }
        let common = Self.commonPaymentMethods
        return common.contains(draft.paymentMethod) ? common : common + [draft.paymentMethod]
    }

    private var placeSection: some View {
        Section {
            LabeledContent {
                TextField(
                    "Mong Kok, or a restaurant name",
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
                nearbyState = .idle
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
