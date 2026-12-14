import SwiftUI
import SwiftData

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
