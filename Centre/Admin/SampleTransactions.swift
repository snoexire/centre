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

    static func addIfNone(to context: ModelContext) {
        let prefix = idPrefix
        let existing = (try? context.fetchCount(FetchDescriptor<CentreExpense>(
            predicate: #Predicate { $0.notificationID.starts(with: prefix) }
        ))) ?? 0
        if existing == 0 {
            try? add(to: context)
            addSampleCards(to: context)
            addSampleBundles(to: context)
        }
    }

    // Screenshots only: Split groups where you're owed, owe, and are settled.
    static func addSampleGroups(to store: SplitStore) {
        guard store.groups.isEmpty else { return }
        func equal(_ title: String, cents: Int, paidBy: UUID, in group: UUID) {
            guard let members = store.groups[group]?.members.keys else { return }
            store.save(SplitExpense(title: title, amountCents: cents, paidBy: paidBy, splitType: .equal,
                                    shares: members.map { SplitShare(memberID: $0, value: 1) },
                                    date: Date().addingTimeInterval(-86_400)), in: group)
        }
        let hotpot = store.createGroup(name: "Hotpot Friday", myName: "Anvay K", guests: ["Greg Kwok", "Mei Chan", "Yuki Tam"])
        if let me = store.me(in: hotpot), let members = store.groups[hotpot]?.members.values,
           let yuki = members.first(where: { $0.displayName == "Yuki Tam" }),
           let mei = members.first(where: { $0.displayName == "Mei Chan" }),
           let greg = members.first(where: { $0.displayName == "Greg Kwok" }) {
            equal("Hotpot King", cents: 128_000, paidBy: me, in: hotpot)
            // Link the sample Hotpot King payment to this group expense.
            if let shared = store.groups[hotpot]?.activeExpenses.first(where: { $0.title == "Hotpot King" }) {
                let context = ModelContext(CentreDataStore.container)
                let prefix = idPrefix
                let payments = (try? context.fetch(FetchDescriptor<CentreExpense>(
                    predicate: #Predicate { $0.notificationID.starts(with: prefix) && $0.merchant == "Hotpot King" }
                ))) ?? []
                for payment in payments {
                    payment.splitGroupID = hotpot.uuidString
                    payment.splitExpenseID = shared.id.uuidString
                    payment.splitPromptHandled = true
                }
                try? context.save()
            }
            store.save(SplitExpense(title: "Taxi home", amountCents: 16_000, paidBy: yuki.id, splitType: .equal,
                                    shares: [me, yuki.id].map { SplitShare(memberID: $0, value: 1) }), in: hotpot)
            store.save(SplitExpense(title: "Bubble tea", amountCents: 12_000, paidBy: greg.id, splitType: .equal,
                                    shares: [greg.id, mei.id].map { SplitShare(memberID: $0, value: 1) },
                                    date: Date().addingTimeInterval(-2 * 86_400)), in: hotpot)
            store.recordPayment(from: mei.id, to: greg.id, amountCents: 5_000, in: hotpot)
        }

        let hall = store.createGroup(name: "Hall 6/F", myName: "Anvay K",
                                     guests: ["Jason Lee", "Kit Ho", "Ling Ma", "Nora Ip", "Ray Fu", "Sue Lo", "Tom Yu"])
        if let jason = store.groups[hall]?.members.values.first(where: { $0.displayName == "Jason Lee" }) {
            equal("Cleaning supplies", cents: 68_000, paidBy: jason.id, in: hall)
        }

        let lunch = store.createGroup(name: "Tutorial lunch", myName: "Anvay K", guests: ["Sam Wong", "Bo Chu"])
        if let me = store.me(in: lunch),
           let sam = store.groups[lunch]?.members.values.first(where: { $0.displayName == "Sam Wong" }) {
            equal("Tsui Wah", cents: 30_000, paidBy: sam.id, in: lunch)
            store.recordPayment(from: me, to: sam.id, amountCents: 10_000, in: lunch)
        }
    }

    // Screenshots only: two bundles, one holding the big group meals.
    private static func addSampleBundles(to context: ModelContext) {
        let prefix = idPrefix
        let samples = (try? context.fetch(FetchDescriptor<CentreExpense>(
            predicate: #Predicate { $0.notificationID.starts(with: prefix) }
        ))) ?? []
        let dinners = CentreBundle(name: "Friday nights", symbol: "fork.knife", colorName: "orange")
        let mongKok = CentreBundle(name: "Saturday in Mong Kok", symbol: "bag.fill", colorName: "purple")
        context.insert(dinners)
        context.insert(mongKok)
        for expense in samples where ["Hotpot King", "Tsui Wah", "Keeta"].contains(expense.merchant) {
            expense.bundleID = dinners.id
        }
        for expense in samples where ["Muji", "Uniqlo", "7-Eleven"].contains(expense.merchant) {
            expense.bundleID = mongKok.id
        }
        try? context.save()
    }

    // Screenshots only: three set-up cards that own this month's card
    // samples, and one new card waiting to be set up.
    private static func addSampleCards(to context: ModelContext) {
        let cards: [(String, String, Bool)] = [
            ("Mox", "Debit card", false), ("ZA Card", "Debit card", true), ("HSBC Red", "Credit card", true)
        ]
        for (index, card) in cards.enumerated() {
            let source = PaymentSourceSettings(notificationLabel: card.0, paymentType: card.1, recordingEnabled: card.2)
            source.hasReviewedDiscovery = true
            source.hasEverEnabledRecording = card.2
            source.createdAt = Date().addingTimeInterval(Double(index - 10))
            context.insert(source)
        }
        let prefix = idPrefix
        let samples = (try? context.fetch(FetchDescriptor<CentreExpense>(
            predicate: #Predicate { $0.notificationID.starts(with: prefix) }
        ))) ?? []
        for expense in samples where expense.paymentMethod == "Credit card" {
            expense.paymentSourceLabel = "hsbc red"
        }
        for expense in samples where expense.paymentMethod == "Debit card" {
            expense.paymentSourceLabel = "za card"
        }
        try? context.save()
        _ = try? PaymentImportService.record(
            title: "BOC Visa", subtitle: "Uniqlo", body: "HK$45.00",
            date: Date().addingTimeInterval(-3600), source: "admin-simulator", context: context
        )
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

// Run Setup Again and the Capture Log moved here from the Control panel.
struct AdminSetupSection: View {
    @AppStorage(OnboardingView.completedKey)
    private var onboardingCompleted = true

    var body: some View {
        Section {
            Button {
                onboardingCompleted = false
            } label: {
                Label("Run Setup Again", systemImage: "arrow.counterclockwise")
            }
            if CaptureLogFeature.isEnabled {
                NavigationLink {
                    CaptureLogView()
                } label: {
                    Label("Capture Log", systemImage: "list.bullet.rectangle")
                }
            }
        } header: {
            Text("Setup")
        }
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
