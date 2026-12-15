import SwiftUI
import SwiftData
import Charts

// The breakdown (Centre Board, Breakdown.html and BreakdownPlaces.html),
// opened by tapping the budget card: the month, how much of the budget is
// used, then Categories (a bar chart) or Places (bubbles and a ranked list).
struct MonthlyBreakdownView: View {
    @Environment(SplitStore.self)
    private var splitStore

    let month: Date

    private enum Mode: String, CaseIterable {
        case categories = "Categories"
        case places = "Places"
    }

    @Query(sort: \CentreExpense.date, order: .reverse)
    private var expenses: [CentreExpense]

    @AppStorage(MonthlyBudget.key)
    private var usualBudgetCents = 0

    @AppStorage(MonthlyBudget.overridesKey)
    private var budgetOverrides = ""

    @State private var mode = Mode.categories
    @State private var editingBudget = false
    @State private var selectedCategory: String?
    @State private var openCategory: String?
    @State private var openPlace: String?

    private var budgetCents: Int {
        MonthlyBudget.cents(for: month, usual: usualBudgetCents, overrides: budgetOverrides)
    }

    private var monthlyExpenses: [CentreExpense] {
        Self.spending(in: month, from: expenses)
    }

    static func spending(in month: Date, from expenses: [CentreExpense]) -> [CentreExpense] {
        // Filter before grouping so top-ups never add a category or a visit,
        // including in the "Other" bubble.
        expenses.filter { !$0.isTopUp && sameMonth($0.date, as: month) }
    }

    private var total: Int { monthlyExpenses.reduce(0) { $0 + $1.countedCents(splitStore) } }

    // "HK$2,180 spent · 73% of your HK$3,000 budget"
    private var subtitle: String {
        var text = "\(hkdWhole(total)) spent"
        if let pace = BudgetPace(spentCents: total, budgetCents: budgetCents, month: month) {
            text += " · \(Int((pace.fractionSpent * 100).rounded()))% of your \(hkdWhole(budgetCents)) budget"
        }
        return text
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(month.formatted(.dateTime.month(.wide)))
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 4, trailing: 20))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                Picker("Show", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }

            if monthlyExpenses.isEmpty {
                Section {
                    ContentUnavailableView("No spending in \(month.formatted(.dateTime.month(.wide)))",
                                           systemImage: "chart.bar")
                }
            } else if mode == .categories {
                categoriesSection
            } else {
                placesSections
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(14)
        .contentMargins(.top, 4, for: .scrollContent)
        .navigationTitle(month.formatted(.dateTime.month(.wide)))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text("") }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editingBudget = true
                } label: {
                    // Icon and word, as on the board ("✎ Budget").
                    HStack(spacing: 6) {
                        Image(systemName: "pencil")
                        Text("Budget")
                    }
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 6)
                }
            }
        }
        .sheet(isPresented: $editingBudget) {
            MonthlyBudgetEditor(month: month)
        }
        .navigationDestination(item: $openCategory) { category in
            TransactionListView(month: month, title: category, category: category)
        }
        .navigationDestination(item: $openPlace) { place in
            TransactionListView(month: month, title: place, place: place)
        }
    }

    // MARK: - Categories

    private struct CategoryTotal: Identifiable {
        var id: String { name }
        let name: String
        let cents: Int
    }

    private var categories: [CategoryTotal] {
        Dictionary(grouping: monthlyExpenses, by: \.category)
            .map { CategoryTotal(name: $0.key, cents: $0.value.reduce(0) { $0 + $1.countedCents(splitStore) }) }
            .sorted { $0.cents == $1.cents ? $0.name < $1.name : $0.cents > $1.cents }
    }

    private var categoriesSection: some View {
        let rows = categories
        let largest = Double(rows.first?.cents ?? 1) / 100
        return Section {
            VStack(alignment: .leading, spacing: 14) {
                Text("By category")
                    .font(.headline)

                Chart(rows) { row in
                    BarMark(
                        x: .value("Spent", Double(row.cents) / 100),
                        y: .value("Category", row.name),
                        height: .ratio(0.7)
                    )
                    .foregroundStyle(row.name == "Needs details" ? Color.gray : categoryColor(row.name))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .annotation(position: .trailing, spacing: 8) {
                        Text(hkdWhole(row.cents))
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                    // The category name in a column to the left of the bar,
                    // level with it (axis labels sat half a row too high).
                    .annotation(position: .leading, alignment: .trailing, spacing: 10,
                                overflowResolution: .init(x: .disabled, y: .disabled)) {
                        Text(row.name)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(width: 96, alignment: .leading)
                    }
                }
                .chartPlotStyle { plot in
                    plot.padding(.leading, 106)
                }
                // Room after the longest bar for its amount.
                .chartXScale(domain: 0...(largest * 1.35))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let amount = value.as(Double.self) {
                                Text(amount.formatted(.number.precision(.fractionLength(0))))
                            }
                        }
                    }
                }
                .chartYAxis(.hidden)
                .chartYSelection(value: $selectedCategory)
                .frame(height: CGFloat(rows.count) * 38 + 24)
                .onChange(of: selectedCategory) { _, category in
                    guard let category else { return }
                    openCategory = category
                    selectedCategory = nil
                }
                .accessibilityChartDescriptor(self)
            }
            .padding(.vertical, 6)
        } footer: {
            Text("Tap a bar to see its payments.")
        }
    }

    // MARK: - Places

    private var places: [PlaceRanking.Place] {
        PlaceRanking.rank(monthlyExpenses.map { ($0.merchant, $0.countedCents(splitStore)) })
    }

    @ViewBuilder
    private var placesSections: some View {
        let ranked = places
        let bubbles = PlaceRanking.bubbles(from: ranked)
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Label("Where you spent", systemImage: "mappin.and.ellipse")
                    .font(.headline)
                Text("Your top places in \(month.formatted(.dateTime.month(.wide))). Bigger bubble, more spent.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .listRowSeparator(.hidden)
            PlaceBubbles(places: bubbles, colorIndex: colorIndex(in: ranked)) { place in
                if place.name != "Other" { openPlace = place.name }
            }
            .frame(height: 330)
            .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 8, trailing: 8))
            .listRowSeparator(.hidden)
        }

        Section {
            ForEach(Array(ranked.enumerated()), id: \.element.id) { rank, place in
                Button {
                    openPlace = place.name
                } label: {
                    HStack(spacing: 12) {
                        Text("\(rank + 1)")
                            .font(.subheadline.bold())
                            .foregroundStyle(.secondary)
                            .frame(width: 22, alignment: .leading)
                            .monospacedDigit()
                        VStack(alignment: .leading, spacing: 1) {
                            Text(place.name)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(PlaceColors.ink(rank))
                            Text(place.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(hkdWhole(place.cents))
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(PlaceColors.ink(rank))
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    // Each place keeps the colour of its rank, so a bubble and its row match.
    private func colorIndex(in ranked: [PlaceRanking.Place]) -> (PlaceRanking.Place) -> Int? {
        { place in place.name == "Other" ? nil : ranked.firstIndex { $0.name == place.name } }
    }
}

extension MonthlyBreakdownView: AXChartDescriptorRepresentable {
    func makeChartDescriptor() -> AXChartDescriptor {
        let rows = categories
        let x = AXCategoricalDataAxisDescriptor(title: "Category", categoryOrder: rows.map(\.name))
        let y = AXNumericDataAxisDescriptor(
            title: "Spent", range: 0...Double(max(rows.first?.cents ?? 0, 1)) / 100, gridlinePositions: []
        ) { hkdWhole(Int($0 * 100)) }
        let series = AXDataSeriesDescriptor(name: "Spending by category", isContinuous: false,
                                            dataPoints: rows.map { .init(x: $0.name, y: Double($0.cents) / 100) })
        return AXChartDescriptor(title: "Spending by category", summary: nil, xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [series])
    }
}
