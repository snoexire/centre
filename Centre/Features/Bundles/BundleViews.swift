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
                color.gradient,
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
                                .fill(BundleStyle.color(named: name).gradient)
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
                                        ? AnyShapeStyle(BundleStyle.color(named: colorName).gradient)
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

    @State private var creating = false

    var body: some View {
        List {
            if bundles.isEmpty {
                ContentUnavailableView {
                    Label("No bundles yet", systemImage: "shippingbox")
                } description: {
                    Text("Group payments into a day out or a trip. Swipe right on a payment and tap Bundle.")
                }
                .listRowBackground(Color.clear)
            }
            ForEach(bundles) { bundle in
                NavigationLink {
                    BundleDetailView(bundle: bundle)
                } label: {
                    HStack(spacing: 12) {
                        bundle.tile(size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bundle.name).font(.body.weight(.medium))
                            Text("\(count(bundle)) payments")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(hkd(total(bundle)))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    }
                }
            }
        }
        .navigationTitle("Bundles")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Bundle", systemImage: "plus") { creating = true }
            }
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                BundleEditor { _ in creating = false }
            }
        }
    }

    private func count(_ bundle: CentreBundle) -> Int {
        expenses.filter { $0.bundleID == bundle.id }.count
    }

    private func total(_ bundle: CentreBundle) -> Int {
        expenses.filter { $0.bundleID == bundle.id }.reduce(0) { $0 + $1.amountInCents }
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
                Menu("More", systemImage: "ellipsis.circle") {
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
                Image(systemName: categorySymbol(part.label))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(
                        categoryColor(part.label).gradient,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                    )
                Text(part.label)
                Spacer()
                Text(hkd(part.cents)).monospacedDigit()
            }
            GeometryReader { proxy in
                Capsule()
                    .fill(categoryColor(part.label).gradient)
                    .frame(width: max(4, proxy.size.width * Double(part.cents) / Double(max(total, 1))))
            }
            .frame(height: 5)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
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
