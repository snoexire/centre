import SwiftUI
import SwiftData

// "Monthly budget" sheet (Centre Board, BudgetEditor.html): a big
// amount, a hint from recent months, quick choices, and whether it's the
// same every month. Opened from Budget in the breakdown and from Monthly
// budget in the Control panel.
struct MonthlyBudgetEditor: View {
    // The month being edited; a one-month budget applies to this month.
    var month = Date()

    @Environment(\.dismiss)
    private var dismiss

    @AppStorage(MonthlyBudget.key)
    private var usualCents = 0

    @AppStorage(MonthlyBudget.overridesKey)
    private var overrides = ""

    @Query(sort: \CentreExpense.date, order: .reverse)
    private var expenses: [CentreExpense]

    // Whole dollars, shown with thousands separators (HK$3,000).
    @State private var dollars: Int?
    @State private var sameEveryMonth = true
    @State private var loaded = false
    @FocusState private var amountFocused: Bool

    private var parsedCents: Int? {
        guard let dollars, dollars > 0, dollars <= 999_999_999 else { return nil }
        return dollars * 100
    }

    static func averageInputs(_ expenses: [CentreExpense]) -> [(cents: Int, date: Date)] {
        expenses.compactMap { $0.isTopUp ? nil : ($0.amountInCents, $0.date) }
    }

    private var recentAverage: Int? {
        MonthlyBudget.recentAverage(of: Self.averageInputs(expenses), before: month)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 8) {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("HK$")
                            TextField("0", value: $dollars, format: .number.grouping(.automatic))
                                .keyboardType(.numberPad)
                                .focused($amountFocused)
                                .fixedSize()
                        }
                        .font(.system(size: 56, weight: .bold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Monthly budget in Hong Kong dollars")

                        if let recentAverage {
                            Text("You've spent about \(hkdWhole(recentAverage)) a month lately")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }

                        // Four chips in a row, or two by two on a narrow screen.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                ForEach(MonthlyBudget.quickChoices, id: \.self) { chip($0) }
                            }
                            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                                GridRow { ForEach(MonthlyBudget.quickChoices.prefix(2), id: \.self) { chip($0) } }
                                GridRow { ForEach(MonthlyBudget.quickChoices.suffix(2), id: \.self) { chip($0) } }
                            }
                        }
                        .padding(.top, 10)
                    }
                    .padding(.vertical, 12)
                    .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                    .listRowBackground(Color.clear)
                }

                Section {
                    Toggle("Same every month", isOn: $sameEveryMonth)
                        .tint(.green)
                } footer: {
                    Text(sameEveryMonth
                         ? "Change it any time from Budget in the breakdown, or Monthly budget in the Control panel."
                         : "This amount is for \(month.formatted(.dateTime.month(.wide).year())) only. Other months keep \(usualCents > 0 ? hkdWhole(usualCents) : "no budget").")
                }

                if usualCents > 0 {
                    Section {
                        Button("Remove budget", role: .destructive) {
                            usualCents = 0
                            overrides = ""
                            dismiss()
                        }
                        .frame(maxWidth: .infinity)
                    } footer: {
                        Text("Removing the budget doesn't delete any payments.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Monthly budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .tint(.primary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .buttonStyle(.glassProminent)
                        .tint(.primary)
                        .disabled(parsedCents == nil)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func chip(_ cents: Int) -> some View {
        let selected = parsedCents == cents
        return Button {
            dollars = cents / 100
        } label: {
            Text(hkdWhole(cents))
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 9)
                .frame(height: 38)
                .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                .background(selected ? Color.primary : Color.centreCard, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let key = MonthlyBudget.monthKey(month)
        let current = MonthlyBudget.decode(overrides)[key] ?? usualCents
        sameEveryMonth = MonthlyBudget.decode(overrides)[key] == nil
        dollars = current > 0 ? current / 100 : nil
        amountFocused = current == 0
    }

    private func save() {
        guard let cents = parsedCents else { return }
        var monthly = MonthlyBudget.decode(overrides)
        let key = MonthlyBudget.monthKey(month)
        if sameEveryMonth {
            usualCents = cents
            monthly[key] = nil
        } else {
            monthly[key] = cents
        }
        overrides = MonthlyBudget.encode(monthly)
        dismiss()
    }
}
