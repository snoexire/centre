import SwiftUI
import SwiftData

// MARK: - Overview

struct ContentView: View {
    @AppStorage("centre.monthlyBudgetInCents")
    private var monthlyBudgetInCents = 0

    @State private var showingBudgetEditor = false
    @Environment(\.modelContext)
    private var context

    @Query(sort: \CentreExpense.date, order: .reverse)
    private var expenses: [CentreExpense]

    @State private var selectedMonth = Date()
    @State private var showingAddExpense = false
    @State private var showingControlPanel = false
    @State private var deleteError: String?

    @StateObject private var notificationRouter =
        CentreNotificationRouter.shared

    @State private var cardApprovalSourceID: String?

    @AppStorage(OnboardingView.completedKey)
    private var onboardingCompleted = false
    @State private var showingOnboarding = false
    @State private var arrivingExpenseID: String?

    @State private var expensePendingDeletion: CentreExpense?
    @State private var splittingExpense: CentreExpense?
    @State private var bundlingExpense: CentreExpense?

    @Query(sort: \CentreBundle.createdAt, order: .reverse)
    private var bundles: [CentreBundle]

    @AppStorage(SplitPrompt.thresholdKey)
    private var splitThresholdCents = SplitPrompt.defaultThresholdCents
    @State private var showingDeleteConfirmation = false

    private var monthlyExpenses: [CentreExpense] {
        expenses.filter {
            sameMonth($0.date, as: selectedMonth)
        }
    }

    private var monthlyTotal: Int {
        monthlyExpenses.reduce(0) {
            $0 + $1.amountInCents
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 24) {
                        monthSelector
                        spendingCard

                        Button {
                            showingBudgetEditor = true
                        } label: {
                            CentreBudgetSemicircle(
                                spentInCents: monthlyTotal,
                                budgetInCents: monthlyBudgetInCents
                            )
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edit your monthly budget")
                    }
                    .padding(.vertical, 4)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                splitPromptSection

                recentTransactions

                bundlesSection
            }
            .listStyle(.insetGrouped)
            .navigationLinkIndicatorVisibility(.hidden)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Centre")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showingControlPanel = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("Control panel")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddExpense = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add expense")
                }
            }
            .sheet(isPresented: $showingAddExpense) {
                ExpenseEditor()
            }
            .sheet(item: $splittingExpense) { expense in
                SplitPaymentSheet(expense: expense)
            }
            .sheet(item: $bundlingExpense) { expense in
                BundlePickerSheet(expenses: [expense])
            }
            .sheet(isPresented: $showingBudgetEditor) {
                MonthlyBudgetEditor(
                    currentBudgetInCents: monthlyBudgetInCents
                ) { newBudgetInCents in
                    monthlyBudgetInCents = newBudgetInCents
                }
            }
            .fullScreenCover(isPresented: $showingOnboarding) {
                OnboardingView()
            }
            .onAppear(perform: startOnboardingIfNeeded)
            .onChange(of: onboardingCompleted) { _, completed in
                // "Run Setup Again" in the Control panel resets this.
                if !completed { showingOnboarding = true }
            }
            .sheet(isPresented: $showingControlPanel) {
                NavigationStack {
                    ControlPanelView()
                }
            }
            .sheet(
                isPresented: Binding(
                    get: { cardApprovalSourceID != nil },
                    set: { if !$0 { cardApprovalSourceID = nil } }
                )
            ) {
                NavigationStack {
                    PaymentSourcesView(
                        initialApprovalSourceID: cardApprovalSourceID
                    )
                }
            }
            .onChange(
                of: notificationRouter.pendingCardSourceID,
                initial: true
            ) {
                _, sourceID in
                guard let sourceID else { return }
                cardApprovalSourceID = sourceID
                notificationRouter.pendingCardSourceID = nil
            }
            .onChange(of: expenses.map(\.notificationID)) { oldIDs, newIDs in
                let oldSet = Set(oldIDs)

                guard let newID = newIDs.first(where: {
                    !oldSet.contains($0)
                }) else {
                    return
                }

                arrivingExpenseID = newID

                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1))

                    if arrivingExpenseID == newID {
                        arrivingExpenseID = nil
                    }
                }
            }
            .alert(
                "The transaction could not be deleted",
                isPresented: Binding(
                    get: { deleteError != nil },
                    set: { if !$0 { deleteError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deleteError ?? "")
            }
            .alert(
                "Permanently delete this transaction?",
                isPresented: $showingDeleteConfirmation,
            ) {
                Button(
                    "Delete permanently",
                    role: .destructive
                ) {
                    if let expense = expensePendingDeletion {
                        deletePreviewExpense(expense)
                    }

                    expensePendingDeletion = nil
                }

                Button("Cancel", role: .cancel) {
                    expensePendingDeletion = nil
                }
            } message: {
                if let expense = expensePendingDeletion {
                    Text(
                        "\(ExpensePlaceAnnotation.displayText(in: expense.merchant)) — "
                        + "\(hkd(expense.amountInCents))\n\n"
                        + "This cannot be undone. Its amount will "
                        + "also be removed from your spending total."
                    )
                } else {
                    Text("This cannot be undone.")
                }
            }
        }
    }
    
    // MARK: Month selector

    private var monthSelector: some View {
        HStack {
            Button {
                changeMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Previous month")

            Spacer()

            Text(
                selectedMonth,
                format: .dateTime.month(.wide).year()
            )
            .font(.headline)

            Spacer()

            Button {
                changeMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Next month")
        }
    }

    // MARK: Spending card

    private var spendingCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Spent this month")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Text(hkd(monthlyTotal))
                    .font(
                        .system(
                            size: 40,
                            weight: .semibold,
                            design: .rounded
                        )
                    )
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }

            Divider()

            HStack {
                Text(
                    "\(monthlyExpenses.count) "
                    + (
                        monthlyExpenses.count == 1
                            ? "transaction"
                            : "transactions"
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                Spacer()

                NavigationLink {
                    MonthlyBreakdownView(
                        month: selectedMonth
                    )
                } label: {
                    HStack(spacing: 5) {
                        Text("View breakdown")

                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.caption)
                    .foregroundStyle(Color.centreGreen)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(22)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 24)
        )
    }

    // MARK: "Split this?"

    private var splitCandidate: CentreExpense? {
        SplitPrompt.candidate(in: expenses, thresholdCents: splitThresholdCents)
    }

    @ViewBuilder
    private var splitPromptSection: some View {
        if let expense = splitCandidate {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        Image("SplitGlyph")
                            .resizable()
                            .scaledToFit()
                            .padding(9)
                            .frame(width: 40, height: 40)
                            .foregroundStyle(.white)
                            .background(
                                Color.indigo.gradient,
                                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                            )
                            .accessibilityHidden(true)
                        Text("\(hkd(expense.amountInCents)) at \(ExpensePlaceAnnotation.displayText(in: expense.merchant)): split this?")
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 10) {
                        Button("Split") {
                            splittingExpense = expense
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)

                        Button("Not now") {
                            markSplitPromptHandled(expense)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                    }
                }
                .padding(.vertical, 6)
            }
            // Seen once is enough: it won't ask about this payment again.
            .onDisappear { markSplitPromptHandled(expense) }
        }
    }

    private func markSplitPromptHandled(_ expense: CentreExpense) {
        guard !expense.splitPromptHandled else { return }
        expense.splitPromptHandled = true
        try? context.save()
    }

    // MARK: Recent transactions

    private var recentTransactions: some View {
        Section {
            if monthlyExpenses.isEmpty {
                emptyState
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else {
                ForEach(
                    Array(monthlyExpenses.prefix(5))
                ) { expense in
                    NavigationLink {
                        ExpenseDetailView(expense: expense)
                    } label: {
                        ExpenseRow(
                            expense: expense,
                            animateArrival: arrivingExpenseID == expense.notificationID
                        )
                    }
                    .swipeActions(
                        edge: .leading,
                        allowsFullSwipe: true
                    ) {
                        Button {
                            splittingExpense = expense
                        } label: {
                            Label("Split", image: "SplitGlyph")
                        }
                        .tint(.indigo)

                        Button {
                            bundlingExpense = expense
                        } label: {
                            Label("Bundle", systemImage: "shippingbox.fill")
                        }
                        .tint(.orange)
                    }
                    .swipeActions(
                        edge: .trailing,
                        allowsFullSwipe: false
                    ) {
                        Button {
                            expensePendingDeletion = expense
                            showingDeleteConfirmation = true
                        } label: {
                            Label(
                                "Delete",
                                systemImage: "trash"
                            )
                        }
                        .tint(.red)
                    }
                }
            }
        } header: {
            HStack {
                Text("Recent transactions")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer()

                if !monthlyExpenses.isEmpty {
                    NavigationLink("See all") {
                        TransactionListView(
                            month: selectedMonth,
                            title: "Transactions"
                        )
                    }
                    .font(.subheadline)
                    .foregroundStyle(Color.centreGreen)
                }
            }
            .textCase(nil)
            .padding(.bottom, 6)
        }
    }

    // MARK: Bundles

    @ViewBuilder
    private var bundlesSection: some View {
        if !bundles.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(bundles.prefix(10)) { bundle in
                            NavigationLink {
                                BundleDetailView(bundle: bundle)
                            } label: {
                                bundleCard(bundle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 2)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } header: {
                HStack {
                    Text("Bundles")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    NavigationLink("See all") {
                        BundleListView()
                    }
                    .font(.subheadline)
                    .foregroundStyle(Color.centreGreen)
                }
                .textCase(nil)
                .padding(.bottom, 6)
            }
        }
    }

    private func bundleCard(_ bundle: CentreBundle) -> some View {
        let items = expenses.filter { $0.bundleID == bundle.id }
        return VStack(alignment: .leading, spacing: 10) {
            bundle.tile(size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(bundle.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(hkd(items.reduce(0) { $0 + $1.amountInCents }))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .frame(width: 128, alignment: .leading)
        .padding(14)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .accessibilityElement(children: .combine)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "tray")
                .font(.largeTitle)
                .foregroundStyle(.secondary)

            Text("No expenses this month")
                .font(.headline)

            Text("Add an expense to start your breakdown.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Add expense") {
                showingAddExpense = true
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 20)
        )
    }

    // MARK: Startup flow

    // New installs see the startup flow; existing testers skip it.
    private func startOnboardingIfNeeded() {
        guard !onboardingCompleted else { return }
        let hasCards = ((try? context.fetchCount(FetchDescriptor<PaymentSourceSettings>())) ?? 0) > 0
        if OnboardingView.isExistingUser(hasExpenses: !expenses.isEmpty, hasCards: hasCards) {
            onboardingCompleted = true
        } else {
            showingOnboarding = true
        }
    }

    // MARK: Deletion

    private func deletePreviewExpense(
        _ expense: CentreExpense
    ) {
        context.delete(expense)

        do {
            try context.save()
        } catch {
            context.rollback()
            deleteError = error.localizedDescription
        }
    }

    // MARK: Month navigation

    private func changeMonth(by amount: Int) {
        let calendar = Calendar.current

        let start = calendar.dateInterval(
            of: .month,
            for: selectedMonth
        )?.start ?? selectedMonth

        if let date = calendar.date(
            byAdding: .month,
            value: amount,
            to: start
        ) {
            selectedMonth = date
        }
    }
}

