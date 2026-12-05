import SwiftUI
import SwiftData

#if DEBUG
// Fake payments to play with: a mix of campus places, MTR, delivery,
// shops and a few big ones for "Split this?". They are marked with a
// "sample-" ID so they can be removed again without touching real ones.
enum SampleTransactions {
    static let idPrefix = "sample-"

    private struct Template {
        let merchant: String
        let category: String
        let method: String
        let cents: ClosedRange<Int>
    }

    private static var templates: [Template] {
        [
            Template(merchant: ExpensePlaceAnnotation.applying(group: .mc, service: "Café", preserving: "Social Corner"),
                     category: "Food", method: "Credit card", cents: 1_800...4_200),
            Template(merchant: ExpensePlaceAnnotation.applying(group: .mc, service: "Canteen", preserving: "FOTD"),
                     category: "Food", method: "Credit card", cents: 3_200...5_800),
            Template(merchant: "Ebeneezer's", category: "Food", method: "Credit card", cents: 4_800...7_500),
            Template(merchant: "Keeta", category: "Food", method: "Credit card", cents: 6_500...16_000),
            Template(merchant: "MTR", category: "Transport", method: "Octopus", cents: 540...2_480),
            Template(merchant: "MTR", category: "Transport", method: "Octopus", cents: 900...1_500),
            Template(merchant: "KMB", category: "Transport", method: "Octopus", cents: 480...1_200),
            Template(merchant: "ParknShop", category: "Groceries", method: "Octopus", cents: 2_500...14_000),
            Template(merchant: "Wellcome", category: "Groceries", method: "Credit card", cents: 3_000...18_000),
            Template(merchant: "7-Eleven", category: "Groceries", method: "Octopus", cents: 1_000...4_500),
            Template(merchant: "Uniqlo", category: "Shopping", method: "Credit card", cents: 9_900...39_900),
            Template(merchant: "Muji", category: "Shopping", method: "Debit card", cents: 4_500...22_000),
            Template(merchant: "Broadway Cinema", category: "Entertainment", method: "Credit card", cents: 8_500...19_000),
            Template(merchant: "CSL Mobile", category: "Bills", method: "Debit card", cents: 9_800...16_800),
            Template(merchant: "Watsons", category: "Health", method: "Octopus", cents: 2_800...12_000),
            Template(merchant: "Octopus purchase", category: "Needs details", method: "Octopus", cents: 1_500...6_000)
        ]
    }

    // Big group meals, for "Split this?" and Split.
    private static let bigOnes = [
        ("Hotpot King", 128_000), ("Tsui Wah", 46_000), ("Hall dinner", 82_000)
    ]

    static func make(count: Int = 50, now: Date = Date(), calendar: Calendar = .current) -> [CentreExpense] {
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        let lastMonthStart = calendar.date(byAdding: .month, value: -1, to: monthStart) ?? monthStart
        var generator = SystemRandomNumberGenerator()

        // About 60% this month, the rest last month. Never in the future.
        func date(thisMonth: Bool) -> Date {
            let start = thisMonth ? monthStart : lastMonthStart
            let end = thisMonth ? now : monthStart
            let span = max(end.timeIntervalSince(start), 60)
            return start.addingTimeInterval(Double.random(in: 0..<span, using: &generator))
        }

        var expenses: [CentreExpense] = []
        for index in 0..<count {
            let thisMonth = index % 5 < 3
            let expense: CentreExpense
            if index < bigOnes.count {
                let big = bigOnes[index]
                expense = CentreExpense(amountInCents: big.1, merchant: big.0, category: "Food",
                                        paymentMethod: "Credit card", date: date(thisMonth: true))
            } else {
                let template = templates.randomElement(using: &generator)!
                // Round to 10 cents, like real prices.
                let cents = Int.random(in: template.cents, using: &generator) / 10 * 10
                expense = CentreExpense(amountInCents: cents, merchant: template.merchant,
                                        category: template.category, paymentMethod: template.method,
                                        date: date(thisMonth: thisMonth))
            }
            expense.notificationID = idPrefix + UUID().uuidString
            expenses.append(expense)
        }
        return expenses
    }

    static func add(count: Int = 50, to context: ModelContext) throws {
        for expense in make(count: count) {
            context.insert(expense)
        }
        try context.save()
    }

    @discardableResult
    static func removeAll(from context: ModelContext) throws -> Int {
        let prefix = idPrefix
        let samples = try context.fetch(FetchDescriptor<CentreExpense>(
            predicate: #Predicate { $0.notificationID.starts(with: prefix) }
        ))
        samples.forEach(context.delete)
        try context.save()
        return samples.count
    }
}

struct AdminSampleDataView: View {
    @Environment(\.modelContext)
    private var context

    @State private var message: String?

    var body: some View {
        Section {
            Button {
                run { try SampleTransactions.add(to: context); return "Added 50 sample transactions." }
            } label: {
                Label("Add 50 sample transactions", systemImage: "wand.and.stars")
            }
            Button(role: .destructive) {
                run { "Removed \(try SampleTransactions.removeAll(from: context)) sample transactions." }
            } label: {
                Label("Remove sample transactions", systemImage: "minus.circle")
            }
            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("Sample data")
        } footer: {
            Text("Fake payments over this month and last month, including three big group meals. Removing them leaves real payments alone.")
        }
    }

    private func run(_ action: () throws -> String) {
        do {
            message = try action()
        } catch {
            context.rollback()
            message = "Failed: \(error.localizedDescription)"
        }
    }
}
#endif
