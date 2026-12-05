import SwiftUI
import SwiftData

// MARK: - Tile

// A bundle's icon: a rounded square in its colour with a white symbol,
// like the category icons.
struct BundleTile: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                color,
                in: RoundedRectangle(cornerRadius: size * 0.325, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}

extension CentreBundle {
    var tile: BundleTile { BundleTile(symbol: symbol, color: color) }

    func tile(size: CGFloat) -> BundleTile {
        BundleTile(symbol: symbol, color: color, size: size)
    }
}

// MARK: - New / edit bundle

struct BundleEditor: View {
    // nil creates a new bundle.
    var bundle: CentreBundle?
    var onSave: (CentreBundle) -> Void

    @Environment(\.modelContext)
    private var context

    @Environment(\.dismiss)
    private var dismiss

    @State private var name = ""
    @State private var symbol = BundleStyle.symbols[0]
    @State private var colorName = BundleStyle.colorNames[0]
    @State private var loaded = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    var body: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    BundleTile(symbol: symbol, color: BundleStyle.color(named: colorName), size: 84)
                    Spacer()
                }
                .listRowBackground(Color.clear)
                TextField("Name, like Japan trip", text: $name)
                    .font(.headline)
            }

            Section("Colour") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                    ForEach(BundleStyle.colorNames, id: \.self) { name in
                        Button {
                            colorName = name
                        } label: {
                            Circle()
                                .fill(BundleStyle.color(named: name))
                                .frame(width: 36, height: 36)
                                .overlay {
                                    if colorName == name {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(name.capitalized)
                        .accessibilityAddTraits(colorName == name ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
            }

            Section("Icon") {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(BundleStyle.symbols, id: \.self) { item in
                        Button {
                            symbol = item
                        } label: {
                            Image(systemName: item)
                                .font(.title3)
                                .frame(width: 52, height: 52)
                                .foregroundStyle(symbol == item ? .white : .primary)
                                .background(
                                    symbol == item
                                        ? AnyShapeStyle(BundleStyle.color(named: colorName))
                                        : AnyShapeStyle(Color(.tertiarySystemFill)),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item)
                        .accessibilityAddTraits(symbol == item ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .navigationTitle(bundle == nil ? "New Bundle" : "Edit Bundle")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(bundle == nil ? "Create" : "Save") { save() }
                    .disabled(trimmedName.isEmpty)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let bundle {
                name = bundle.name
                symbol = bundle.symbol
                colorName = bundle.colorName
            }
        }
    }

    private var trimmedName: String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
    }

    private func save() {
        let target: CentreBundle
        if let bundle {
            target = bundle
            target.name = trimmedName
            target.symbol = symbol
            target.colorName = colorName
        } else {
            target = CentreBundle(name: trimmedName, symbol: symbol, colorName: colorName)
            context.insert(target)
        }
        try? context.save()
        onSave(target)
    }
}

// MARK: - Add payments to a bundle

struct BundlePickerSheet: View {
    let expenses: [CentreExpense]
    var onDone: () -> Void = {}

    @Environment(\.modelContext)
    private var context

    @Environment(\.dismiss)
    private var dismiss

    @Query(sort: \CentreBundle.createdAt, order: .reverse)
    private var bundles: [CentreBundle]

    @State private var creating = false

    private var total: Int { expenses.reduce(0) { $0 + $1.amountInCents } }

    // The bundle every chosen payment is already in, if they share one.
    private var currentBundle: CentreBundle? {
        let ids = Set(expenses.map(\.bundleID))
        guard ids.count == 1, let id = ids.first ?? nil else { return nil }
        return bundles.first { $0.id == id }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(
                        expenses.count == 1
                            ? "\(ExpensePlaceAnnotation.displayText(in: expenses[0].merchant)) · \(hkd(total))"
                            : "\(expenses.count) payments · \(hkd(total))"
                    )
                    .font(.headline)
                }

                Section {
                    Button {
                        creating = true
                    } label: {
                        Label {
                            Text("New Bundle")
                        } icon: {
                            BundleTile(symbol: "plus", color: .gray, size: 32)
                        }
                    }
                }

                if !bundles.isEmpty {
                    Section("Your bundles") {
                        ForEach(bundles) { bundle in
                            Button {
                                add(to: bundle)
                            } label: {
                                HStack(spacing: 12) {
                                    bundle.tile(size: 32)
                                    Text(bundle.name).foregroundStyle(.primary)
                                    Spacer()
                                    if bundle.id == currentBundle?.id {
                                        Image(systemName: "checkmark").foregroundStyle(.tint)
                                    }
                                }
                            }
                        }
                    }
                }

                if let currentBundle {
                    Section {
                        Button("Remove from \(currentBundle.name)", role: .destructive) {
                            setBundle(nil)
                        }
                    }
                }
            }
            .navigationTitle("Add to Bundle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $creating) {
                BundleEditor { bundle in add(to: bundle) }
            }
        }
    }

    private func add(to bundle: CentreBundle) {
        setBundle(bundle.id)
    }

    private func setBundle(_ id: String?) {
        for expense in expenses {
            expense.bundleID = id
        }
        try? context.save()
        onDone()
        dismiss()
    }
}

// MARK: - All bundles

struct BundleListView: View {
    @Query(sort: \CentreBundle.createdAt, order: .reverse)
    private var bundles: [CentreBundle]

    @Query private var expenses: [CentreExpense]

    @Environment(SplitStore.self)
    private var splitStore

    @State private var creating = false

    var body: some View {
        Group {
            if bundles.isEmpty {
                ContentUnavailableView {
                    Label("No bundles yet", systemImage: "shippingbox")
                } description: {
                    Text("Group payments into a day out or a trip.")
                } actions: {
                    Button("New Bundle") { creating = true }
                        .buttonStyle(.centrePrimaryCompact)
                }
            } else {
                List {
                    Section {
                        Label {
                            Text("In Spending, swipe right on a payment and tap Bundle, or tap Select in See all.")
                        } icon: {
                            Image(systemName: "hand.tap")
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }

                    ForEach(bundles) { bundle in
                        Section {
                            NavigationLink {
                                BundleDetailView(bundle: bundle)
                            } label: {
                                BundleCard(
                                    name: bundle.name,
                                    figures: figures(for: bundle)
                                )
                            }
                            .listRowInsets(EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18))
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(12)
                .navigationLinkIndicatorVisibility(.hidden)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Bundles")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Bundle", systemImage: "plus") { creating = true }
                    .buttonStyle(.glassProminent)
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                BundleEditor { _ in creating = false }
            }
        }
    }

    private func figures(for bundle: CentreBundle) -> BundleFigures {
        let items = expenses.filter { $0.bundleID == bundle.id }
        return BundleFigures(payments: items.map { expense in
            let split = SplitSummary(expense: expense, store: splitStore)
            return .init(cents: expense.amountInCents, category: expense.category, date: expense.date,
                         myShareCents: split?.myShareCents, owedBackCents: split?.owedBackCents)
        })
    }
}

// What a bundle card shows. Pure maths, so it is tested.
nonisolated struct BundleFigures: Equatable {
    struct Payment: Equatable {
        let cents: Int
        let category: String
        let date: Date
        // Set when the payment was split with a group.
        var myShareCents: Int? = nil
        var owedBackCents: Int? = nil
    }

    let summary: BundleSummary
    // Cost you · Your share · To get back, when any payment was split.
    let costCents: Int
    let myShareCents: Int
    let owedBackCents: Int
    let hasSplit: Bool

    init(payments: [Payment]) {
        summary = BundleSummary(payments: payments.map { ($0.cents, $0.category, $0.date) })
        costCents = payments.reduce(0) { $0 + $1.cents }
        myShareCents = payments.reduce(0) { $0 + ($1.myShareCents ?? $1.cents) }
        owedBackCents = payments.reduce(0) { $0 + ($1.owedBackCents ?? 0) }
        hasSplit = payments.contains { $0.myShareCents != nil }
    }

    // "3–9 Dec · 24 payments", "30 Nov · 6 payments", "No payments yet".
    func subtitle(calendar: Calendar = .current) -> String {
        guard let first = summary.firstDate, let last = summary.lastDate else { return "No payments yet" }
        let count = summary.count == 1 ? "1 payment" : "\(summary.count) payments"
        let dayMonth = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let range: String
        if calendar.isDate(first, inSameDayAs: last) {
            range = first.formatted(dayMonth)
        } else if calendar.isDate(first, equalTo: last, toGranularity: .month) {
            range = "\(first.formatted(.dateTime.day()))–\(last.formatted(dayMonth))"
        } else {
            range = "\(first.formatted(dayMonth)) – \(last.formatted(dayMonth))"
        }
        return "\(range) · \(count)"
    }
}

// One bundle on the Bundles tab: name, dates, total and a category bar.
struct BundleCard: View {
    let name: String
    let figures: BundleFigures

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.title3.bold())
                        .lineLimit(2)
                    Text(figures.subtitle())
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if figures.hasSplit {
                    HStack(spacing: 6) {
                        Image("SplitGlyph")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 16, height: 16)
                        Text("Split")
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(.tertiarySystemFill), in: Capsule())
                } else {
                    Text(hkd(figures.costCents))
                        .font(.headline.bold())
                        .monospacedDigit()
                }
            }

            if figures.costCents > 0 {
                CategoryBar(parts: figures.summary.byCategory.map { ($0.label, $0.cents) }, height: 8, fills: true)
            }

            if figures.hasSplit {
                HStack(alignment: .top) {
                    figure("Cost you", hkdWhole(figures.costCents))
                    figure("Your share", hkdWhole(figures.myShareCents))
                    figure("To get back", hkdWhole(figures.owedBackCents),
                           color: figures.owedBackCents > 0 ? .moneyOwed : .primary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func figure(_ title: String, _ value: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.body.bold()).monospacedDigit().foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Bundle page

struct BundleDetailView: View {
    let bundle: CentreBundle

    @Environment(\.modelContext)
    private var context

    @Environment(\.dismiss)
    private var dismiss

    @Query private var payments: [CentreExpense]

    @Environment(SplitStore.self)
    private var splitStore

    @State private var editing = false
    @State private var confirmingDelete = false

    init(bundle: CentreBundle) {
        self.bundle = bundle
        let id = bundle.id
        _payments = Query(
            filter: #Predicate<CentreExpense> { $0.bundleID == id },
            sort: \CentreExpense.date,
            order: .reverse
        )
    }

    private var summary: BundleSummary {
        BundleSummary(payments: payments.map { ($0.amountInCents, $0.category, $0.date) })
    }

    var body: some View {
        let summary = summary
        List {
            Section {
                VStack(spacing: 12) {
                    bundle.tile(size: 84)
                    Text(bundle.name)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text(hkd(summary.totalCents))
                        .font(.system(size: 36, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                    Text(subtitle(summary))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .listRowBackground(Color.clear)

            let figures = BundleFigures(payments: payments.map { expense in
                let split = SplitSummary(expense: expense, store: splitStore)
                return .init(cents: expense.amountInCents, category: expense.category, date: expense.date,
                             myShareCents: split?.myShareCents, owedBackCents: split?.owedBackCents)
            })
            if figures.hasSplit {
                Section {
                    HStack(alignment: .top) {
                        splitFigure("Cost you", figures.costCents, color: .primary)
                        splitFigure("Your share", figures.myShareCents, color: .primary)
                        splitFigure("To get back", figures.owedBackCents,
                                    color: figures.owedBackCents > 0 ? .moneyOwed : .primary)
                    }
                    .accessibilityElement(children: .combine)
                } footer: {
                    Text("Cost you is what you paid. To get back is what friends owe you for these payments.")
                }
            }

            if summary.byCategory.count > 1 {
                Section("By category") {
                    ForEach(summary.byCategory) { part in
                        categoryRow(part, total: summary.totalCents)
                    }
                }
            }

            if summary.byDay.count > 1 {
                Section("By day") {
                    ForEach(summary.byDay, id: \.day) { day in
                        LabeledContent(
                            day.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)),
                            value: hkd(day.cents)
                        )
                        .monospacedDigit()
                    }
                }
            }

            Section("Payments") {
                if payments.isEmpty {
                    Text("Swipe right on a payment and tap Bundle to add it here.")
                        .foregroundStyle(.secondary)
                }
                ForEach(payments) { expense in
                    NavigationLink {
                        ExpenseDetailView(expense: expense)
                    } label: {
                        ExpenseRow(expense: expense)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button {
                            expense.bundleID = nil
                            try? context.save()
                        } label: {
                            Label("Remove", systemImage: "minus.circle")
                        }
                        .tint(.gray)
                    }
                }
            }
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .navigationTitle(bundle.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Edit Bundle", systemImage: "pencil") { editing = true }
                    Button("Delete Bundle", systemImage: "trash", role: .destructive) {
                        confirmingDelete = true
                    }
                }
            }
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                BundleEditor(bundle: bundle) { _ in editing = false }
            }
        }
        .alert("Delete \(bundle.name)?", isPresented: $confirmingDelete) {
            Button("Delete Bundle", role: .destructive) { deleteBundle() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The payments stay in your spending. Only the bundle is removed.")
        }
    }

    private func subtitle(_ summary: BundleSummary) -> String {
        let count = summary.count == 1 ? "1 payment" : "\(summary.count) payments"
        guard let first = summary.firstDate, let last = summary.lastDate else { return count }
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let range = Calendar.current.isDate(first, inSameDayAs: last)
            ? first.formatted(style)
            : "\(first.formatted(style)) – \(last.formatted(style))"
        return "\(count) · \(range)"
    }

    private func categoryRow(_ part: BundleSummary.Part, total: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                CategoryIcon(category: part.label, size: 26)
                Text(part.label)
                Spacer()
                Text(hkd(part.cents)).monospacedDigit()
            }
            GeometryReader { proxy in
                Capsule()
                    .fill(categoryColor(part.label))
                    .frame(width: max(4, proxy.size.width * Double(part.cents) / Double(max(total, 1))))
            }
            .frame(height: 5)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func splitFigure(_ title: String, _ cents: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(hkd(cents)).font(.body.bold()).monospacedDigit().foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func deleteBundle() {
        for expense in payments {
            expense.bundleID = nil
        }
        context.delete(bundle)
        try? context.save()
        dismiss()
    }
}
