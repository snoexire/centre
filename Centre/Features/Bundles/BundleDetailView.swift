import SwiftUI
import SwiftData

// MARK: - Bundle page

struct BundleDetailView: View {
    let bundle: CentreBundle

    @Environment(\.modelContext)
    var context

    @Environment(\.dismiss)
    private var dismiss

    @Query var payments: [CentreExpense]

    @Environment(SplitStore.self)
    private var splitStore

    @State private var editing = false
    @State private var confirmingDelete = false
    // The payments the Split sheet is open for: the whole bundle, one
    // swiped payment or the selected ones.
    @State var splitting: [CentreExpense] = []
    @State var opened: CentreExpense?
    @State var showingSplits = false
    @State var showingDays = false

    // Hold a payment to select several, like See all.
    @State var selecting = false
    @State private var selection = Set<PersistentIdentifier>()
    @State private var heldID: PersistentIdentifier?
    @State var holds = 0
    @State private var finished = 0

    @Environment(\.accessibilityReduceMotion)
    var reduceMotion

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
    var linkedGroupName: String? {
        guard let id = bundle.linkedGroupID, let ledger = splitStore.groups[id] else { return nil }
        if splitStore.isPair(ledger) {
            return ledger.other(than: splitStore.me(in: id))?.displayName
        }
        return ledger.group?.name
    }

    var body: some View {
        let summary = summary
        List(selection: $selection) {
            summarySection(summary)
            linkedGroupSection
            categorySection(summary)
            paymentsSection
            daySection(summary)
        }
        .listStyle(.insetGrouped)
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

    func beginSelecting(with id: PersistentIdentifier) {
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
