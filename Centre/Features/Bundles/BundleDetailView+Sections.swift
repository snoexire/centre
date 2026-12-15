import SwiftUI
import SwiftData
import Foundation

extension BundleDetailView {
    func summarySection(_ summary: BundleSummary) -> some View {
        Section {
            // Bold, left-aligned title, like the rest of the Centre Board.
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    bundle.tile(size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bundle.name)
                            .font(.title2.bold())
                            .lineLimit(2)
                            .accessibilityAddTraits(.isHeader)
                        Text(subtitle(summary))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Text(hkd(summary.totalCents))
                    .font(.system(size: 36, weight: .bold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
        .listRowBackground(Color.clear)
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

    @ViewBuilder
    var linkedGroupSection: some View {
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
    }

    @ViewBuilder
    func categorySection(_ summary: BundleSummary) -> some View {
        if summary.byCategory.count > 1 {
            Section("By category") {
                ForEach(summary.byCategory) { part in
                    categoryRow(part, total: summary.totalCents)
                }
            }
        }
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

    var paymentsSection: some View {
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
    }

    @ViewBuilder
    func daySection(_ summary: BundleSummary) -> some View {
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
}
