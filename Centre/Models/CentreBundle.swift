import Foundation
import SwiftData
import SwiftUI

// A group of your own payments: a day out, a trip, hall move-in.
// Local only, like the rest of your spending. A payment points to its
// bundle with CentreExpense.bundleID, so it can be in one bundle only.
@Model
final class CentreBundle {
    var id: String = UUID().uuidString
    var name: String = ""
    var symbol: String = "shippingbox.fill"
    var colorName: String = "indigo"
    var createdAt: Date = Date()
    // Linked Split group (later step): payments sent to Split go there.
    var splitGroupID: String? = nil

    init(name: String, symbol: String, colorName: String) {
        self.name = name
        self.symbol = symbol
        self.colorName = colorName
    }

    var color: Color { BundleStyle.color(named: colorName) }
}

enum BundleStyle {
    static let symbols = [
        "shippingbox.fill", "airplane", "fork.knife", "cup.and.saucer.fill",
        "bag.fill", "gift.fill", "house.fill", "graduationcap.fill",
        "figure.walk", "music.note", "gamecontroller.fill", "heart.fill",
        "sun.max.fill", "moon.stars.fill", "tram.fill", "camera.fill"
    ]

    static let colorNames = [
        "indigo", "blue", "teal", "green", "yellow", "orange", "red", "pink", "purple", "gray"
    ]

    static func color(named name: String) -> Color {
        switch name {
        case "blue": .blue
        case "teal": .teal
        case "green": .green
        case "yellow": .yellow
        case "orange": .orange
        case "red": .red
        case "pink": .pink
        case "purple": .purple
        case "gray": .gray
        default: .indigo
        }
    }
}

// Totals for a bundle page. Pure maths, so it is easy to test.
nonisolated struct BundleSummary: Equatable {
    struct Part: Equatable, Identifiable {
        var id: String { label }
        let label: String
        let cents: Int
    }

    let totalCents: Int
    let count: Int
    let firstDate: Date?
    let lastDate: Date?
    // Largest first.
    let byCategory: [Part]
    // Newest day first; labels are the start of each day.
    let byDay: [(day: Date, cents: Int)]

    static func == (lhs: BundleSummary, rhs: BundleSummary) -> Bool {
        lhs.totalCents == rhs.totalCents && lhs.count == rhs.count
            && lhs.byCategory == rhs.byCategory
            && lhs.byDay.map(\.day) == rhs.byDay.map(\.day)
            && lhs.byDay.map(\.cents) == rhs.byDay.map(\.cents)
    }

    init(
        payments: [(cents: Int, category: String, date: Date)],
        calendar: Calendar = .current
    ) {
        totalCents = payments.reduce(0) { $0 + $1.cents }
        count = payments.count
        firstDate = payments.map(\.date).min()
        lastDate = payments.map(\.date).max()

        var categories: [String: Int] = [:]
        var days: [Date: Int] = [:]
        for payment in payments {
            categories[payment.category, default: 0] += payment.cents
            days[calendar.startOfDay(for: payment.date), default: 0] += payment.cents
        }
        byCategory = categories
            .map { Part(label: $0.key, cents: $0.value) }
            .sorted { $0.cents == $1.cents ? $0.label < $1.label : $0.cents > $1.cents }
        byDay = days
            .map { (day: $0.key, cents: $0.value) }
            .sorted { $0.day > $1.day }
    }
}
