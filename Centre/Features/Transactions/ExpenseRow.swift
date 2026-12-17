import SwiftUI
import Foundation

// MARK: - Transaction row

struct ExpenseRow: View {
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    
    @Environment(\.dynamicTypeSize)
    private var typeSize

    let expense: CentreExpense
    var animateArrival: Bool = false
    
    @State private var arrivalVisible = false
    @State private var showingArrivalHighlight = false
    
    private var needsDetails: Bool {
        expense.category == "Needs details"
    }
    
    private var waitingForEntrance: Bool {
        animateArrival && !arrivalVisible
    }
    
    var body: some View {
        rowContent
            .padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(
                        Color.primary.opacity(
                            showingArrivalHighlight ? 0.08 : 0
                        )
                    )
                    .padding(.horizontal, -6)
            }
            .opacity(waitingForEntrance ? 0 : 1)
            .scaleEffect(
                waitingForEntrance && !reduceMotion ? 0.96 : 1
            )
            .offset(
                y: waitingForEntrance && !reduceMotion ? -10 : 0
            )
            .task(id: animateArrival) {
                guard animateArrival else {
                    arrivalVisible = false
                    showingArrivalHighlight = false
                    return
                }
                
                arrivalVisible = false
                showingArrivalHighlight = true
                
                do {
                    try await Task.sleep(
                        for: .milliseconds(30)
                    )
                } catch {
                    return
                }
                
                let entranceAnimation: Animation =
                reduceMotion
                ? .easeOut(duration: 0.2)
                : .spring(
                    response: 0.4,
                    dampingFraction: 0.8
                )
                
                withAnimation(entranceAnimation) {
                    arrivalVisible = true
                }
                
                do {
                    try await Task.sleep(
                        for: .milliseconds(450)
                    )
                } catch {
                    return
                }
                
                withAnimation(.easeOut(duration: 0.35)) {
                    showingArrivalHighlight = false
                }
            }
    }
    
    private var rowContent: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                             : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            CategoryIcon(category: expense.category)

            VStack(alignment: .leading, spacing: 2) {
                Text(Self.title(for: expense))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(stacked ? nil : 1)

                Text(Self.subtitle(for: expense))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(stacked ? nil : (CountryName.paidIn(expense) == nil ? 1 : 2))
            }

            if !stacked { Spacer(minLength: 8) }

            VStack(alignment: stacked ? .leading : .trailing, spacing: 2) {
                if let original = expense.originalAmountText {
                    // Paid in another currency: what was paid, then the HK$ estimate.
                    Text(original)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(expense.isWaitingForRate ? "Getting HK$ rate…" : "≈ \(hkd(expense.amountInCents))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text(hkd(expense.amountInCents))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                }
            }
            .monospacedDigit()
            .fixedSize(horizontal: !stacked, vertical: false)
        }
        .accessibilityElement(children: .combine)
    }

    // "Social Corner", or the place when no one is named
    // ("Morningside College · Laundry" for an Octopus payment).
    static func title(for expense: CentreExpense) -> String {
        let recipient = ExpensePlaceAnnotation.merchant(in: expense.merchant)
        if !ExpensePlaceAnnotation.isUnnamed(recipient) { return recipient }
        return ExpensePlaceAnnotation.placeName(in: expense.merchant)
            ?? (recipient.isEmpty ? "Payment" : recipient)
    }

    // "Morningside Café · Card · 10:05", "Near Mong Kok · Octopus · 10:05",
    // "Food · Octopus · Yesterday", or "Near Shaw College · tap to add details".
    static func subtitle(for expense: CentreExpense, now: Date = Date(), calendar: Calendar = .current) -> String {
        let place = ExpensePlaceAnnotation.placeName(in: expense.merchant)
        let paidIn = CountryName.paidIn(expense)
        let area = expense.areaName.map { "Near \($0)" }
        if expense.category == "Needs details" {
            let campusPlace = ExpensePlaceAnnotation.group(in: expense.merchant) == nil ? nil : place
            return [paidIn, campusPlace.map { "Near \($0)" } ?? area, "tap to add details"]
                .compactMap { $0 }
                .joined(separator: " · ")
        }
        let recipient = ExpensePlaceAnnotation.merchant(in: expense.merchant)
        let firstPart = (place != nil && !ExpensePlaceAnnotation.isUnnamed(recipient)) ? place!
            : (place == nil ? area : nil) ?? expense.category
        return [paidIn, firstPart, shortMethod(expense.paymentMethod), when(expense.date, now: now, calendar: calendar)]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    static func shortMethod(_ method: String) -> String {
        switch method {
        case "Credit card", "Debit card": "Card"
        default: method
        }
    }

    // "12:41" today, "Yesterday", otherwise "4 Dec".
    static func when(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(.dateTime.hour().minute())
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
}
