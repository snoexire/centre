import SwiftUI
import Foundation

func hkd(_ cents: Int) -> String {
    // Decimal keeps cents exact; Double can round them.
    (Decimal(cents) / 100).formatted(
        .currency(code: "HKD")
            .locale(Locale(identifier: "en_HK"))
    )
}

func categorySymbol(_ category: String) -> String {
    switch category {
    case "Food":
        return "fork.knife"
    case "Groceries":
        return "basket.fill"
    case "Transport":
        return "tram.fill"
    case "Shopping":
        return "bag.fill"
    case "Entertainment":
        return "ticket.fill"
    case "Bills":
        return "doc.text.fill"
    case "Health":
        return "cross.case.fill"
    case "Transfer":
        return "arrow.left.arrow.right"
    case TopUpMerchants.category:
        return "plus.circle.fill"
    default:
        return "square.grid.2x2.fill"
    }
}

// One system colour per category, for icons (Apple Music style:
// a rounded square with a white symbol). "Needs details" stays grey
// so the blue dot on it stands out.
func categoryColor(_ category: String) -> Color {
    switch category {
    case "Food": .green
    case "Groceries": .orange
    case "Transport": .teal
    case "Shopping": .purple
    case "Entertainment": .indigo
    case "Bills": .yellow
    case "Health": .red
    case "Transfer": .pink
    case TopUpMerchants.category: .cyan
    default: .gray
    }
}

func sameMonth(_ date: Date, as month: Date) -> Bool {
    Calendar.current.isDate(
        date,
        equalTo: month,
        toGranularity: .month
    )
}
