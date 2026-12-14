import SwiftUI
import UIKit
import Foundation

extension ContentView {
    // MARK: Spending card

    private var pace: BudgetPace? {
        BudgetPace(spentCents: monthlyTotal, budgetCents: monthlyBudgetInCents, month: selectedMonth)
    }

    // Where the ring should end up: spent ÷ budget.
    private var ringTarget: Double { pace?.fractionSpent ?? 0 }

    // Ring on the left; one big number and one line on the right. Tap the
    // card for the breakdown; press and hold the ring for the details.
    var spendingCard: some View {
        // A real button, so a tap anywhere on the card always opens the
        // breakdown (a tap gesture inside a list row was unreliable).
        Button {
            // Letting go after holding the ring shouldn't also open it.
            if suppressCardTap {
                suppressCardTap = false
                return
            }
            showingBreakdown = true
        } label: {
            cardContent
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cardAccessibilityLabel)
        .accessibilityHint("Opens the breakdown")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { showingBreakdown = true }
        .onAppear {
            // Fill the ring from empty each time Spending appears.
            ringProgress = 0
            ringRedness = 0
            ringAppearance += 1
        }
        .task(id: "\(ringTarget)-\(ringAppearance)") {
            await animateRing(to: ringTarget)
        }
    }

    private var cardContent: some View {
        HStack(alignment: .center, spacing: 20) {
            BudgetRing(
                progress: ringProgress,
                redness: ringRedness,
                isHighlighted: holdingRing && !reduceMotion
            )
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: holdingRing)
            .contentShape(Circle())
            .onLongPressGesture(minimumDuration: 0.25, maximumDistance: 40) {
                holdingRing = true
                suppressCardTap = true
                // A soft tap the moment the hold registers.
                holdHaptic.impactOccurred(intensity: 1)
            } onPressingChanged: { pressing in
                if pressing {
                    holdHaptic.prepare()
                } else {
                    holdingRing = false
                }
            }

            ZStack(alignment: .leading) {
                cardSummary
                    .opacity(holdingRing ? 0 : 1)
                cardDetails
                    .opacity(holdingRing ? 1 : 0)
            }
            .animation(.easeInOut(duration: 0.2), value: holdingRing)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 18)
                .padding(.trailing, 16)
                .accessibilityHidden(true)
        }
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // "HK$2,180" and "HK$820 left" (green) or "HK$1,078 over" (red).
    private var cardSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(hkdWhole(monthlyTotal))
                .font(.system(size: 34, weight: .bold))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            if let pace {
                Text(pace.isOver ? "\(hkdWhole(-pace.leftCents)) over" : "\(hkdWhole(pace.leftCents)) left")
                    .font(.subheadline.bold())
                    .monospacedDigit()
                    .foregroundStyle(pace.isOver ? Color.moneyOwe : Color.moneyOwed)
            } else {
                Button("Set a monthly budget") { showingBudgetEditor = true }
                    .font(.subheadline.bold())
                    .buttonStyle(.borderless)
            }
        }
    }

    // Shown while the ring is held: the exact figures.
    private var cardDetails: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Spent in \(selectedMonth.formatted(.dateTime.month(.wide)))")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(hkd(monthlyTotal))
                .font(.title2.bold())
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(monthlyBudgetInCents > 0 ? "of your \(hkdWhole(monthlyBudgetInCents)) budget" : "No budget set")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(monthlyExpenses.count == 1 ? "1 payment" : "\(monthlyExpenses.count) payments")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            // Under budget this month: what you can spend each day until
            // the month ends. Over budget, or a past month: nothing more.
            if let allowance = Self.dailyAllowanceText(pace: pace, month: selectedMonth) {
                Text(allowance)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    // "about HK$63 a day until 31 Dec", or nil when over budget, without a
    // budget, or for a month that has ended.
    static func dailyAllowanceText(pace: BudgetPace?, month: Date, calendar: Calendar = .current) -> String? {
        guard let pace, !pace.isOver, let perDay = pace.perDayCents,
              let lastDay = calendar.dateInterval(of: .month, for: month)
                .flatMap({ calendar.date(byAdding: .day, value: -1, to: $0.end) }) else {
            return nil
        }
        return "about \(hkdWhole(perDay)) a day until \(lastDay.formatted(.dateTime.day().month(.abbreviated)))"
    }

    private var cardAccessibilityLabel: String {
        var parts = ["Spent \(hkd(monthlyTotal)) in \(selectedMonth.formatted(.dateTime.month(.wide)))"]
        if let pace {
            parts.append(pace.isOver ? "\(hkdWhole(-pace.leftCents)) over budget" : "\(hkdWhole(pace.leftCents)) left")
            parts.append("of your \(hkdWhole(monthlyBudgetInCents)) budget")
        }
        if let allowance = Self.dailyAllowanceText(pace: pace, month: selectedMonth) {
            parts.append(allowance)
        }
        return parts.joined(separator: ", ")
    }

    // Green fills up to the budget; past it, the ring turns red and the
    // overspend fills from the top. Reduce Motion jumps straight there.
    private func animateRing(to target: Double) async {
        let target = min(max(target, 0), 2)
        if reduceMotion {
            ringProgress = target
            ringRedness = target > 1 ? 1 : 0
            return
        }
        if target > 1 {
            if ringProgress < 1 {
                let duration = 0.25 + 0.9 * (1 - ringProgress)
                withAnimation(.easeInOut(duration: duration)) { ringProgress = 1 }
                try? await Task.sleep(for: .seconds(duration + 0.1))
            }
            if ringRedness < 1 {
                withAnimation(.easeInOut(duration: 0.3)) { ringRedness = 1 }
                try? await Task.sleep(for: .seconds(0.3))
            }
            withAnimation(.easeInOut(duration: 0.8)) { ringProgress = target }
        } else {
            if ringRedness > 0 {
                withAnimation(.easeInOut(duration: 0.3)) { ringRedness = 0 }
                try? await Task.sleep(for: .seconds(0.3))
            }
            withAnimation(.easeInOut(duration: 1.0)) { ringProgress = target }
        }
    }
}
