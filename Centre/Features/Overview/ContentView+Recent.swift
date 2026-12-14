import SwiftUI
import UIKit

extension ContentView {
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
    var recentTransactions: some View {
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
}
