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

    @Environment(SplitStore.self)
    private var splitStore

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
        if let group = bundle.linkedGroupID, splitStore.groups[group] == nil {
            bundle.splitGroupID = nil
        }
        bundle.add(expenses)
        try? context.save()
        onDone()
        dismiss()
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
    @State private var splittingBundle: CentreBundle?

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
                            Text("In Spending, swipe right on a payment and tap Bundle, or hold one in See all. Swipe right on a bundle to split it.")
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
                        let items = expenses.filter { $0.bundleID == bundle.id }
                        Section {
                            NavigationLink {
                                BundleDetailView(bundle: bundle)
                            } label: {
                                BundleCard(
                                    name: bundle.name,
                                    figures: figures(for: bundle),
                                    splitCount: items.splitGroupCount
                                )
                            }
                            .listRowInsets(EdgeInsets(top: 18, leading: 18, bottom: 18, trailing: 18))
                            // Swipe right to split the whole bundle.
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if !items.unsplit.isEmpty {
                                    Button {
                                        splittingBundle = bundle
                                    } label: {
                                        Label("Split", image: "SplitGlyph")
                                    }
                                    .tint(.indigo)
                                }
                            }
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
        .sheet(item: $splittingBundle) { bundle in
            SplitPaymentSheet(
                expenses: expenses.filter { $0.bundleID == bundle.id }.unsplit,
                source: bundle.name,
                linking: bundle
            )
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
    var splitCount = 0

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
                Text(hkd(figures.costCents))
                    .font(.headline.bold())
                    .monospacedDigit()
            }

            if figures.costCents > 0 {
                CategoryBar(parts: figures.summary.byCategory.map { ($0.label, $0.cents) }, height: 8, fills: true)
            }

            if figures.hasSplit {
                BundleShareFigures(figures: figures)
            } else if splitCount > 0 {
                BundleSplitCount(count: splitCount)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// "In 2 splits", for a bundle whose payments are in Split groups.
// Cost you · Your share · To get back, once a payment in the bundle is split.
struct BundleShareFigures: View {
    let figures: BundleFigures

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            figure("Cost you", figures.costCents, color: .primary)
            figure("Your share", figures.myShareCents, color: .primary)
            figure("To get back", figures.owedBackCents,
                   color: figures.owedBackCents > 0 ? .moneyOwed : .secondary)
        }
    }

    private func figure(_ title: String, _ cents: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(hkd(cents))
                .font(.subheadline.bold())
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BundleSplitCount: View {
    let count: Int

    var body: some View {
        Label {
            Text(count == 1 ? "In 1 split" : "In \(count) splits")
        } icon: {
            Image("SplitGlyph")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 14, height: 14)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.indigo)
    }
}

extension Array where Element == CentreExpense {
    // How many Split groups these payments are in (split or waiting).
    var splitGroupCount: Int { Set(compactMap(\.splitGroupID)).count }
    // Payments not split yet and not waiting in a group.
    var unsplit: [CentreExpense] { filter { $0.splitGroupID == nil } }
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
    // The payments the Split sheet is open for: the whole bundle, one
    // swiped payment or the selected ones.
    @State private var splitting: [CentreExpense] = []
    @State private var opened: CentreExpense?
    @State private var showingSplits = false
    @State private var showingDays = false

    // Hold a payment to select several, like See all.
    @State private var selecting = false
    @State private var selection = Set<PersistentIdentifier>()
    @State private var heldID: PersistentIdentifier?
    @State private var holds = 0
    @State private var finished = 0

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    private var selected: [CentreExpense] { payments.filter { selection.contains($0.persistentModelID) } }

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

    // The linked Split group's name, or nil when there's none or it's gone.
    private var linkedGroupName: String? {
        guard let id = bundle.linkedGroupID, let ledger = splitStore.groups[id] else { return nil }
        if splitStore.isPair(ledger) {
            return ledger.other(than: splitStore.me(in: id))?.displayName
        }
        return ledger.group?.name
    }

    var body: some View {
        let summary = summary
        List(selection: $selection) {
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
                    if payments.splitGroupCount > 0 {
                        Button { showingSplits = true } label: {
                            HStack(spacing: 4) {
                                BundleSplitCount(count: payments.splitGroupCount)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.indigo)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.indigo.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Shows the splits these payments are in")
                    }
                    if summary.totalCents > 0 {
                        CategoryBar(parts: summary.byCategory.map { ($0.label, $0.cents) }, height: 8, fills: true)
                            .padding(.top, 4)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .listRowBackground(Color.clear)

            if let groupName = linkedGroupName {
                Section {
                    Label {
                        Text("New payments here wait in \(Text(groupName).bold()) to be split.")
                    } icon: {
                        Image("SplitGlyph").renderingMode(.template)
                            .resizable().scaledToFit().frame(width: 18, height: 18)
                    }
                    .font(.subheadline)
                    Button("Stop adding to \(groupName)", role: .destructive) {
                        bundle.splitGroupID = nil
                        try? context.save()
                    }
                }
            }

            if summary.byCategory.count > 1 {
                Section("By category") {
                    ForEach(summary.byCategory) { part in
                        categoryRow(part, total: summary.totalCents)
                    }
                }
            }

            Section("Payments") {
                if payments.isEmpty {
                    Text("Swipe right on a payment and tap Bundle to add it here.")
                        .foregroundStyle(.secondary)
                }
                ForEach(payments) { expense in
                    Group {
                        if selecting {
                            ExpenseRow(expense: expense)
                        } else {
                            HoldToSelectRow {
                                opened = expense
                            } onHold: {
                                holds += 1
                                beginSelecting(with: expense.persistentModelID)
                            } label: {
                                ExpenseRow(expense: expense)
                            }
                        }
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            splitting = [expense]
                        } label: {
                            Label("Split", image: "SplitGlyph")
                        }
                        .tint(.indigo)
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

            // Folded away by default; tap the header to open.
            if summary.byDay.count > 1 {
                Section {
                    if showingDays {
                        ForEach(summary.byDay, id: \.day) { day in
                            LabeledContent(
                                day.day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)),
                                value: hkd(day.cents)
                            )
                            .monospacedDigit()
                        }
                    }
                } header: {
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) { showingDays.toggle() }
                    } label: {
                        HStack {
                            Text("By day")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .rotationEffect(.degrees(showingDays ? 90 : 0))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(showingDays ? "Open" : "Closed")
                }
            }
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .navigationTitle(bundle.name)
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.editMode, .constant(selecting ? .active : .inactive))
        .toolbar(selecting ? .hidden : .automatic, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if selecting {
                    Button("Done") { endSelecting() }
                } else {
                    Menu("More", systemImage: "ellipsis") {
                        if !payments.isEmpty {
                            Button("Select", systemImage: "checkmark.circle") { withAnimation { selecting = true } }
                        }
                        Button("Edit Bundle", systemImage: "pencil") { editing = true }
                        Button("Delete Bundle", systemImage: "trash", role: .destructive) {
                            confirmingDelete = true
                        }
                    }
                }
            }
            if selecting {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Remove", systemImage: "minus.circle") {
                        for expense in selected { expense.bundleID = nil }
                        try? context.save()
                        endSelecting()
                    }
                    .tint(.red)
                    .disabled(selection.isEmpty)
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    SelectionCountPill(count: selection.count,
                                       cents: selected.reduce(0) { $0 + $1.amountInCents })
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItemGroup(placement: .bottomBar) {

                    Button {
                        splitting = selected
                    } label: {
                        Label("Split", image: "SplitGlyph")
                    }
                    .tint(.indigo)
                    .disabled(selection.isEmpty)
                }
            }
        }
        .navigationDestination(item: $opened) { expense in
            ExpenseDetailView(expense: expense)
        }
        .navigationDestination(isPresented: $showingSplits) {
            BundleSplitsView(bundleName: bundle.name, payments: payments)
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                BundleEditor(bundle: bundle) { _ in editing = false }
            }
        }
        // The whole bundle, the selected payments or one swiped payment.
        // Several wait in the group you pick until you set their split.
        .sheet(isPresented: Binding(
            get: { !splitting.isEmpty },
            set: { if !$0 { splitting = [] } }
        )) {
            SplitPaymentSheet(expenses: splitting, source: bundle.name) {
                finished += 1
                endSelecting()
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: holds)
        .sensoryFeedback(trigger: selection) { old, new in
            if new.isEmpty || new == old { return nil }
            if old.isEmpty, new.count == 1, new.first == heldID { return nil }
            return .selection
        }
        .sensoryFeedback(.success, trigger: finished)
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

    private func beginSelecting(with id: PersistentIdentifier) {
        heldID = id
        withAnimation(reduceMotion ? nil : .default) {
            selecting = true
            selection = [id]
        }
    }

    private func endSelecting() {
        withAnimation(reduceMotion ? nil : .default) {
            selecting = false
            selection.removeAll()
        }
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
