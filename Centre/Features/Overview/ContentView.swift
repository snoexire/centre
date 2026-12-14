import SwiftUI
import UIKit
import SwiftData

// MARK: - Overview

struct ContentView: View {
    @AppStorage(MonthlyBudget.key)
    private var usualBudgetCents = 0

    @AppStorage(MonthlyBudget.overridesKey)
    private var budgetOverrides = ""

    // The selected month's budget: its own amount, or the usual one.
    var monthlyBudgetInCents: Int {
        MonthlyBudget.cents(for: selectedMonth, usual: usualBudgetCents, overrides: budgetOverrides)
    }

    @State var showingBudgetEditor = false
    @Environment(\.modelContext)
    private var context

    @Query(sort: \CentreExpense.date, order: .reverse)
    var expenses: [CentreExpense]

    @State var selectedMonth = Date()
    @State var showingAddExpense = false
    @State private var showingControlPanel = false
    @State private var deleteError: String?

    @StateObject private var notificationRouter =
        CentreNotificationRouter.shared

    @State private var cardApprovalSourceID: String?
    // Opened from a payment notification.
    @State private var notifiedExpense: CentreExpense?

    @AppStorage(OnboardingView.completedKey)
    private var onboardingCompleted = false
    @State private var showingOnboarding = false
    @State private var askingAboutYou = false
    @State var arrivingExpenseID: String?

    @State var expensePendingDeletion: CentreExpense?
    @State var splittingExpense: CentreExpense?
    @State var bundlingExpense: CentreExpense?
    @State private var bundled = 0


    // The budget ring's animated state, and whether it's being held.
    @State var ringProgress = 0.0
    @State var ringRedness = 0.0
    @State var ringAppearance = 0
    @State var holdingRing = false
    @State var suppressCardTap = false
    let holdHaptic = UIImpactFeedbackGenerator(style: .soft)
    @State var showingBreakdown = false
    @Environment(SplitStore.self)
    private var splitStore

    @Environment(\.accessibilityReduceMotion)
    var reduceMotion

    @State var showingDeleteConfirmation = false

    var monthlyExpenses: [CentreExpense] {
        expenses.filter {
            sameMonth($0.date, as: selectedMonth)
        }
    }

    var monthlyTotal: Int {
        monthlyExpenses.reduce(0) {
            $0 + $1.countedCents(splitStore)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    header
                        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 14, trailing: 20))
                    spendingCard
                        .listRowInsets(EdgeInsets())
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                recentTransactions
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(14)
            .contentMargins(.top, 0, for: .scrollContent)
            .navigationLinkIndicatorVisibility(.hidden)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Centre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The month pill: ‹ December 2026 ›
                ToolbarItem(placement: .principal) {
                    monthPill
                }
            }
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
                    .buttonStyle(.glassProminent)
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
                BundlePickerSheet(expenses: [expense]) { bundled += 1 }
            }
            .sensoryFeedback(.success, trigger: bundled)
            .navigationDestination(isPresented: $showingBreakdown) {
                MonthlyBreakdownView(month: selectedMonth)
            }
            .sheet(isPresented: $showingBudgetEditor) {
                MonthlyBudgetEditor(month: selectedMonth)
            }
            .fullScreenCover(isPresented: $showingOnboarding) {
                OnboardingView()
            }
            .sheet(isPresented: $askingAboutYou) {
                AboutYouSheet()
            }
            .onAppear(perform: startOnboardingIfNeeded)
            .onChange(of: onboardingCompleted) { _, completed in
                // "Run Setup Again" in Admin Tools resets this. Close the
                // Control panel first so the setup can be shown.
                guard !completed else { return }
                showingControlPanel = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(450))
                    showingOnboarding = true
                }
            }
            .sheet(isPresented: $showingControlPanel) {
                NavigationStack {
                    ControlPanelView()
                }
                .settingsTint()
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
            .navigationDestination(item: $notifiedExpense) { expense in
                ExpenseDetailView(expense: expense)
            }
            .onChange(of: notificationRouter.pendingExpenseID, initial: true) { _, id in
                guard let id else { return }
                notificationRouter.pendingExpenseID = nil
                var request = FetchDescriptor<CentreExpense>(
                    predicate: #Predicate { $0.notificationID == id }
                )
                request.fetchLimit = 1
                guard let expense = try? context.fetch(request).first else { return }
                // Close whatever is covering Spending, so the payment shows.
                showingControlPanel = false
                showingAddExpense = false
                showingBudgetEditor = false
                showingBreakdown = false
                splittingExpense = nil
                bundlingExpense = nil
                cardApprovalSourceID = nil
                notifiedExpense = expense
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

    // MARK: Startup flow

    // New installs see the startup flow; existing testers skip it.
    private func startOnboardingIfNeeded() {
        if !onboardingCompleted {
            let hasCards = ((try? context.fetchCount(FetchDescriptor<PaymentSourceSettings>())) ?? 0) > 0
            guard OnboardingView.isExistingUser(hasExpenses: !expenses.isEmpty, hasCards: hasCards) else {
                showingOnboarding = true
                return
            }
            onboardingCompleted = true
        }
        // Set up before setup asked for a name and college.
        askingAboutYou = AboutYou.isMissing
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
}
