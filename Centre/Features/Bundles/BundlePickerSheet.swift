import SwiftUI
import SwiftData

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
