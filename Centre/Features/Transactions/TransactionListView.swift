import SwiftUI
import SwiftData
import Foundation

// MARK: - Filtered transactions

struct TransactionListView: View {
    @Environment(\.modelContext)
    private var context

    @Environment(\.editMode)
    private var editMode

    let month: Date
    let title: String

    var category: String? = nil
    var paymentMethod: String? = nil
    // A place from the breakdown's Places view (PlaceRanking.name).
    var place: String? = nil

    @Query(sort: \CentreExpense.date, order: .reverse)
    private var expenses: [CentreExpense]

    @State private var deleteError: String?
    @State private var recordsPendingDeletion: [CentreExpense] = []
    @State private var showingDeleteConfirmation = false
    @State private var splittingExpense: CentreExpense?
    @State private var bundling: [CentreExpense] = []
    @State private var selecting = false
    @State private var selection = Set<PersistentIdentifier>()

    private var selectedExpenses: [CentreExpense] {
        filtered.filter { selection.contains($0.persistentModelID) }
    }

    private var filtered: [CentreExpense] {
        expenses.filter { expense in
            sameMonth(expense.date, as: month)
                && (
                    category == nil
                    || expense.category == category
                )
                && (
                    paymentMethod == nil
                    || expense.paymentMethod == paymentMethod
                )
                && (
                    place == nil
                    || PlaceRanking.name(for: expense.merchant) == place
                )
        }
    }

    private var total: Int {
        filtered.reduce(0) {
            $0 + $1.amountInCents
        }
    }

    var body: some View {
        List(selection: $selection) {
            Section {
                LabeledContent(
                    month.formatted(
                        .dateTime.month(.wide).year()
                    ),
                    value: hkd(total)
                )
            }

            Section {
                if filtered.isEmpty {
                    Text("No matching transactions.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filtered) { expense in
                        NavigationLink {
                            ExpenseDetailView(expense: expense)
                        } label: {
                            ExpenseRow(expense: expense)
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
                                bundling = [expense]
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
                                requestDeletion([expense])
                            } label: {
                                Label(
                                    "Delete",
                                    systemImage: "trash"
                                )
                            }
                            .tint(.red)
                        }
                    }
                    .onDelete { offsets in
                        let records = filtered

                        requestDeletion(
                            offsets.map { records[$0] }
                        )
                    }
                }
            }
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $splittingExpense) { expense in
            SplitPaymentSheet(expense: expense)
        }
        .environment(\.editMode, .constant(selecting ? .active : .inactive))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !filtered.isEmpty {
                    Button(selecting ? "Done" : "Select") {
                        withAnimation {
                            selecting.toggle()
                            selection.removeAll()
                        }
                    }
                }
            }
            if selecting {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Add to Bundle", systemImage: "shippingbox") {
                        bundling = selectedExpenses
                    }
                    .disabled(selection.isEmpty)

                    Spacer()

                    Text(selection.isEmpty ? "Select payments" : "\(selection.count) · \(hkd(selectedExpenses.reduce(0) { $0 + $1.amountInCents }))")
                        .font(.footnote)
                        .monospacedDigit()

                    Spacer()

                    Button {
                        splittingExpense = selectedExpenses.first
                    } label: {
                        Label("Split", image: "SplitGlyph")
                    }
                    .disabled(selection.count != 1)

                    Button("Delete", systemImage: "trash", role: .destructive) {
                        requestDeletion(selectedExpenses)
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { !bundling.isEmpty },
            set: { if !$0 { bundling = [] } }
        )) {
            BundlePickerSheet(expenses: bundling) {
                selecting = false
                selection.removeAll()
            }
        }
        .alert(
            recordsPendingDeletion.count == 1
                ? "Permanently delete this transaction?"
                : "Permanently delete these transactions?",
            isPresented: $showingDeleteConfirmation,

        ) {
            Button(
                "Delete permanently",
                role: .destructive
            ) {
                deletePendingExpenses()
            }

            Button("Cancel", role: .cancel) {
                recordsPendingDeletion = []
            }
        } message: {
            if recordsPendingDeletion.count == 1,
               let expense = recordsPendingDeletion.first {
                Text(
                    "\(ExpensePlaceAnnotation.displayText(in: expense.merchant)) — "
                    + "\(hkd(expense.amountInCents))\n\n"
                    + "This cannot be undone. Its amount will "
                    + "also be removed from your spending total."
                )
            } else {
                Text(
                    "This cannot be undone. Deleted amounts "
                    + "will also be removed from your spending total."
                )
            }
        }
        .alert(
            "Couldn't delete transaction",
            isPresented: Binding(
                get: {
                    deleteError != nil
                },
                set: { isPresented in
                    if !isPresented {
                        deleteError = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteError ?? "")
        }
    }

    private func requestDeletion(
        _ records: [CentreExpense]
    ) {
        recordsPendingDeletion = records
        showingDeleteConfirmation = true
    }

    private func deletePendingExpenses() {
        defer {
            recordsPendingDeletion = []
            selection.removeAll()
        }

        for expense in recordsPendingDeletion {
            context.delete(expense)
        }

        do {
            try context.save()
        } catch {
            context.rollback()
            deleteError = error.localizedDescription
        }
    }
}
