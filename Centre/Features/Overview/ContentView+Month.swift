import SwiftUI
import Foundation

extension ContentView {
    // MARK: Header

    // "Centre" under the top bar.
    var header: some View {
        Text("Centre")
            .font(.largeTitle.bold())
            .accessibilityAddTraits(.isHeader)
    }

    // ‹ December 2026 › in the middle of the top bar. The arrows change
    // month; tapping the name opens a list of months.
    var monthPill: some View {
        HStack(spacing: 2) {
            Button {
                changeMonth(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 32, height: 32)
            }
            .disabled(!canGoBack)
            .accessibilityLabel("Previous month")

            NavigationLink {
                MonthPickerView(selection: $selectedMonth, months: availableMonths)
            } label: {
                Text(selectedMonth.formatted(.dateTime.month(.wide).year()))
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 4)
            }
            .accessibilityHint("Choose another month")

            Button {
                changeMonth(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 32, height: 32)
            }
            .disabled(!canGoForward)
            .accessibilityLabel("Next month")
        }
        .font(.callout.weight(.semibold))
        .padding(.horizontal, 4)
        .frame(height: 40)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var canGoForward: Bool {
        !Calendar.current.isDate(selectedMonth, equalTo: Date(), toGranularity: .month) && selectedMonth < Date()
    }

    private var canGoBack: Bool {
        guard let oldest = availableMonths.last else { return false }
        return selectedMonth > oldest
            && !Calendar.current.isDate(selectedMonth, equalTo: oldest, toGranularity: .month)
    }

    private func changeMonth(by amount: Int) {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .month, for: selectedMonth)?.start ?? selectedMonth
        if let month = calendar.date(byAdding: .month, value: amount, to: start) {
            selectedMonth = month
        }
    }

    // Every month from the first payment to now, newest first.
    private var availableMonths: [Date] {
        let calendar = Calendar.current
        let now = calendar.dateInterval(of: .month, for: Date())?.start ?? Date()
        let first = expenses.last.flatMap { calendar.dateInterval(of: .month, for: $0.date)?.start } ?? now
        var months: [Date] = []
        var month = now
        while month >= first, months.count < 120 {
            months.append(month)
            guard let previous = calendar.date(byAdding: .month, value: -1, to: month) else { break }
            month = previous
        }
        return months
    }
}
