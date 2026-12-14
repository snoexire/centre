import SwiftUI
import Foundation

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
