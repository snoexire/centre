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
    private var monthlyBudgetInCents: Int {
        MonthlyBudget.cents(for: selectedMonth, usual: usualBudgetCents, overrides: budgetOverrides)
    }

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


    // The budget ring's animated state, and whether it's being held.
    @State private var ringProgress = 0.0
    @State private var ringRedness = 0.0
    @State private var ringAppearance = 0
    @State private var holdingRing = false
    @State private var suppressCardTap = false
    private let holdHaptic = UIImpactFeedbackGenerator(style: .soft)
    @State private var showingBreakdown = false

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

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
                    header
                        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 14, trailing: 20))
                    spendingCard
                        .listRowInsets(EdgeInsets())
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                splitPromptSection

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
                BundlePickerSheet(expenses: [expense])
            }
            .navigationDestination(isPresented: $showingBreakdown) {
                MonthlyBreakdownView(month: selectedMonth)
            }
            .sheet(isPresented: $showingBudgetEditor) {
                MonthlyBudgetEditor(month: selectedMonth)
            }
            .fullScreenCover(isPresented: $showingOnboarding) {
                OnboardingView()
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
    
    // MARK: Header

    // "Centre" under the top bar.
    private var header: some View {
        Text("Centre")
            .font(.largeTitle.bold())
            .accessibilityAddTraits(.isHeader)
    }

    // ‹ December 2026 › in the middle of the top bar. The arrows change
    // month; tapping the name opens a list of months.
    private var monthPill: some View {
        HStack(spacing: 2) {
            Button {
                changeMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 32, height: 32)
            }
            .disabled(!canGoBack)
            .accessibilityLabel("Previous month")

            NavigationLink {
                MonthPickerView(selection: $selectedMonth, months: availableMonths)
            } label: {
                Text(selectedMonth.formatted(.dateTime.month(.wide).year()))
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 4)
            }
            .accessibilityHint("Choose another month")

            Button {
                changeMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 32, height: 32)
            }
            .disabled(!canGoForward)
            .accessibilityLabel("Next month")
        }
        .font(.callout.weight(.semibold))
        .padding(.horizontal, 4)
        .frame(height: 40)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var canGoForward: Bool {
        !Calendar.current.isDate(selectedMonth, equalTo: Date(), toGranularity: .month) && selectedMonth < Date()
    }

    private var canGoBack: Bool {
        guard let oldest = availableMonths.last else { return false }
        return selectedMonth > oldest
            && !Calendar.current.isDate(selectedMonth, equalTo: oldest, toGranularity: .month)
    }

    private func changeMonth(by amount: Int) {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .month, for: selectedMonth)?.start ?? selectedMonth
        if let month = calendar.date(byAdding: .month, value: amount, to: start) {
            selectedMonth = month
        }
    }

    // Every month from the first payment to now, newest first.
    private var availableMonths: [Date] {
        let calendar = Calendar.current
        let now = calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
        let first = expenses.last.flatMap { calendar.dateInterval(of: .month, for: $0.date)?.start } ?? now
        var months: [Date] = []
        var month = now
        while month >= first, months.count < 120 {
            months.append(month)
            guard let previous = calendar.date(byAdding: .month, value: -1, to: month) else { break }
            month = previous
        }
        return months
    }

    // MARK: Spending card

    private var pace: BudgetPace? {
        BudgetPace(spentCents: monthlyTotal, budgetCents: monthlyBudgetInCents, month: selectedMonth)
    }

    // Where the ring should end up: spent ÷ budget.
    private var ringTarget: Double { pace?.fractionSpent ?? 0 }

    // Ring on the left; one big number and one line on the right. Tap the
    // card for the breakdown; press and hold the ring for the details.
    private var spendingCard: some View {
        // A real button, so a tap anywhere on the card always opens the
        // breakdown (a tap gesture inside a list row was unreliable).
        Button {
            // Letting go after holding the ring shouldn't also open it.
            if suppressCardTap {
                suppressCardTap = false
                return
            }
            showingBreakdown = true
        } label: {
            cardContent
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cardAccessibilityLabel)
        .accessibilityHint("Opens the breakdown")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { showingBreakdown = true }
        .onAppear {
            // Fill the ring from empty each time Spending appears.
            ringProgress = 0
            ringRedness = 0
            ringAppearance += 1
        }
        .task(id: "\(ringTarget)-\(ringAppearance)") {
            await animateRing(to: ringTarget)
        }
    }

    private var cardContent: some View {
        HStack(alignment: .center, spacing: 20) {
            BudgetRing(
                progress: ringProgress,
                redness: ringRedness,
                isHighlighted: holdingRing && !reduceMotion
            )
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: holdingRing)
            .contentShape(Circle())
            .onLongPressGesture(minimumDuration: 0.25, maximumDistance: 40) {
                holdingRing = true
                suppressCardTap = true
                // A soft tap the moment the hold registers.
                holdHaptic.impactOccurred(intensity: 1)
            } onPressingChanged: { pressing in
                if pressing {
                    holdHaptic.prepare()
                } else {
                    holdingRing = false
                }
            }

            ZStack(alignment: .leading) {
                cardSummary
                    .opacity(holdingRing ? 0 : 1)
                cardDetails
                    .opacity(holdingRing ? 1 : 0)
            }
            .animation(.easeInOut(duration: 0.2), value: holdingRing)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 18)
                .padding(.trailing, 16)
                .accessibilityHidden(true)
        }
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // "HK$2,180" and "HK$820 left" (green) or "HK$1,078 over" (red).
    private var cardSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(hkdWhole(monthlyTotal))
                .font(.system(size: 34, weight: .bold))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if let pace {
                Text(pace.isOver ? "\(hkdWhole(-pace.leftCents)) over" : "\(hkdWhole(pace.leftCents)) left")
                    .font(.subheadline.bold())
                    .monospacedDigit()
                    .foregroundStyle(pace.isOver ? Color.moneyOwe : Color.moneyOwed)
            } else {
                Button("Set a monthly budget") { showingBudgetEditor = true }
                    .font(.subheadline.bold())
                    .buttonStyle(.borderless)
            }
        }
    }

    // Shown while the ring is held: the exact figures.
    private var cardDetails: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Spent in \(selectedMonth.formatted(.dateTime.month(.wide)))")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(hkd(monthlyTotal))
                .font(.title2.bold())
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(monthlyBudgetInCents > 0 ? "of your \(hkdWhole(monthlyBudgetInCents)) budget" : "No budget set")
                .font(.footnote)
                .foregroundStyle(.secondary)
            // Under budget this month: what you can spend each day until
            // the month ends. Over budget, or a past month: nothing more.
            if let allowance = Self.dailyAllowanceText(pace: pace, month: selectedMonth) {
                Text(allowance)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    // "about HK$63 a day until 31 Dec", or nil when over budget, without a
    // budget, or for a month that has ended.
    static func dailyAllowanceText(pace: BudgetPace?, month: Date, calendar: Calendar = .current) -> String? {
        guard let pace, !pace.isOver, let perDay = pace.perDayCents,
              let lastDay = calendar.dateInterval(of: .month, for: month)
                .flatMap({ calendar.date(byAdding: .day, value: -1, to: $0.end) }) else {
            return nil
        }
        return "about \(hkdWhole(perDay)) a day until \(lastDay.formatted(.dateTime.day().month(.abbreviated)))"
    }

    private var cardAccessibilityLabel: String {
        var parts = ["Spent \(hkd(monthlyTotal)) in \(selectedMonth.formatted(.dateTime.month(.wide)))"]
        if let pace {
            parts.append(pace.isOver ? "\(hkdWhole(-pace.leftCents)) over budget" : "\(hkdWhole(pace.leftCents)) left")
            parts.append("of your \(hkdWhole(monthlyBudgetInCents)) budget")
        }
        if let allowance = Self.dailyAllowanceText(pace: pace, month: selectedMonth) {
            parts.append(allowance)
        }
        return parts.joined(separator: ", ")
    }

    // Green fills up to the budget; past it, the ring turns red and the
    // overspend fills from the top. Reduce Motion jumps straight there.
    private func animateRing(to target: Double) async {
        let target = min(max(target, 0), 2)
        if reduceMotion {
            ringProgress = target
            ringRedness = target > 1 ? 1 : 0
            return
        }
        if target > 1 {
            if ringProgress < 1 {
                let duration = 0.25 + 0.9 * (1 - ringProgress)
                withAnimation(.easeInOut(duration: duration)) { ringProgress = 1 }
                try? await Task.sleep(for: .seconds(duration + 0.1))
            }
            if ringRedness < 1 {
                withAnimation(.easeInOut(duration: 0.3)) { ringRedness = 1 }
                try? await Task.sleep(for: .seconds(0.3))
            }
            withAnimation(.easeInOut(duration: 0.8)) { ringProgress = target }
        } else {
            if ringRedness > 0 {
                withAnimation(.easeInOut(duration: 0.3)) { ringRedness = 0 }
                try? await Task.sleep(for: .seconds(0.3))
            }
            withAnimation(.easeInOut(duration: 1.0)) { ringProgress = target }
        }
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
                                Color.indigo,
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
                        .buttonStyle(.centreSmall)

                        Button("Not now") {
                            markSplitPromptHandled(expense)
                        }
                        .buttonStyle(.centreSmallSecondary)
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

    // List section headers are dimmed, so "Recent" is a plain row.
    private var recentHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Recent")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            Spacer()

            if !monthlyExpenses.isEmpty {
                NavigationLink {
                    TransactionListView(
                        month: selectedMonth,
                        title: "Transactions"
                    )
                } label: {
                    Text("See all")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.centreGreen)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var recentTransactions: some View {
        Section {
            recentHeader
                .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 0, trailing: 20))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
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
        }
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
}
