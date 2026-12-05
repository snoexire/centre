import Foundation

// The monthly budget: one amount for every month, plus optional amounts
// for single months ("Same every month" off in the budget editor).
// Stored in UserDefaults so @AppStorage views update by themselves.
nonisolated enum MonthlyBudget {
    static let key = "centre.monthlyBudgetInCents"
    // "2026-12=300000;2027-01=250000"
    static let overridesKey = "centre.monthlyBudgetOverrides"

    static let quickChoices = [250_000, 300_000, 350_000, 400_000]

    static func monthKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    static func decode(_ text: String) -> [String: Int] {
        var result: [String: Int] = [:]
        for pair in text.split(separator: ";") {
            let parts = pair.split(separator: "=")
            if parts.count == 2, let cents = Int(parts[1]), cents > 0 {
                result[String(parts[0])] = cents
            }
        }
        return result
    }

    static func encode(_ overrides: [String: Int]) -> String {
        overrides.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ";")
    }

    // The budget for a month: its own amount if set, else the usual one.
    static func cents(for month: Date, usual: Int, overrides: String, calendar: Calendar = .current) -> Int {
        decode(overrides)[monthKey(month, calendar: calendar)] ?? usual
    }

    // "You've spent about HK$3,200 a month lately": the average of up to
    // three full months before this one that had any spending.
    static func recentAverage(
        of payments: [(cents: Int, date: Date)],
        before month: Date,
        calendar: Calendar = .current
    ) -> Int? {
        guard let start = calendar.dateInterval(of: .month, for: month)?.start else { return nil }
        var totals: [Int] = []
        for back in 1...3 {
            guard let monthStart = calendar.date(byAdding: .month, value: -back, to: start),
                  let interval = calendar.dateInterval(of: .month, for: monthStart) else { continue }
            let total = payments.filter { interval.contains($0.date) }.reduce(0) { $0 + $1.cents }
            if total > 0 { totals.append(total) }
        }
        guard !totals.isEmpty else { return nil }
        return totals.reduce(0, +) / totals.count
    }
}
