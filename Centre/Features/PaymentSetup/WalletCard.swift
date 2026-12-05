import SwiftUI

// Flat card colours (no gradients). The first three are given out in
// turn; supporters can pick any.
enum CardColor: String, CaseIterable, Identifiable {
    case graphite, slate, silver, navy, forest, plum

    var id: String { rawValue }

    static let automatic: [CardColor] = [.graphite, .slate, .silver]

    var name: String { rawValue.capitalized }

    var fill: Color {
        switch self {
        case .graphite: Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
        case .slate: Color(red: 0x6E / 255, green: 0x7B / 255, blue: 0x8B / 255)
        case .silver: Color(red: 0xD1 / 255, green: 0xD1 / 255, blue: 0xD6 / 255)
        case .navy: Color(red: 0x1F / 255, green: 0x2A / 255, blue: 0x44 / 255)
        case .forest: Color(red: 0x23 / 255, green: 0x42 / 255, blue: 0x2F / 255)
        case .plum: Color(red: 0x3E / 255, green: 0x2A / 255, blue: 0x47 / 255)
        }
    }

    // Text on the card: dark on silver, white on the rest.
    var ink: Color { self == .silver ? Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x11 / 255) : .white }

    // The automatic colour used least by these cards, first in order on a tie.
    static func leastUsed(by sources: [PaymentSourceSettings]) -> CardColor {
        let used = sources.compactMap { CardColor(rawValue: $0.colorName) }
        return automatic.min { a, b in
            used.filter { $0 == a }.count < used.filter { $0 == b }.count
        } ?? .graphite
    }
}

// One card's month: total and spending by category, largest first.
nonisolated struct CardMonth: Equatable {
    var totalCents = 0
    var byCategory: [(category: String, cents: Int)] = []

    static func == (lhs: CardMonth, rhs: CardMonth) -> Bool {
        lhs.totalCents == rhs.totalCents
            && lhs.byCategory.map(\.category) == rhs.byCategory.map(\.category)
            && lhs.byCategory.map(\.cents) == rhs.byCategory.map(\.cents)
    }

    init() {}

    init(payments: [(cents: Int, category: String)]) {
        var totals: [String: Int] = [:]
        for payment in payments where payment.category != "Needs details" {
            totals[payment.category, default: 0] += payment.cents
        }
        totalCents = payments.reduce(0) { $0 + $1.cents }
        byCategory = totals
            .map { (category: $0.key, cents: $0.value) }
            .sorted { $0.cents == $1.cents ? $0.category < $1.category : $0.cents > $1.cents }
    }
}

// "Credit" / "Debit" for the pill, nil for anything else.
func cardTypeLabel(_ paymentType: String) -> String? {
    switch paymentType {
    case "Credit card": "Credit"
    case "Debit card": "Debit"
    default: nil
    }
}

// A Wallet-style card: label top left, Credit or Debit top right, the
// month and a thin category bar bottom left, the Centre logo bottom right.
struct WalletCardView: View {
    let label: String
    let paymentType: String
    let color: CardColor
    let isRecording: Bool
    let month: CardMonth
    // Set by a stack so cards keep their full size when overlapped.
    var size: CGSize? = nil

    var body: some View {
        VStack(alignment: .leading) {
            HStack(alignment: .top) {
                Text(label)
                    .font(.headline.weight(.bold))
                    .lineLimit(1)
                Spacer()
                if let type = cardTypeLabel(paymentType) {
                    Text(type.uppercased())
                        .font(.caption.weight(.bold))
                        .kerning(0.7)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.gray.opacity(0.28), in: Capsule())
                }
            }
            Spacer()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isRecording ? Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255) : Color.gray)
                            .frame(width: 8, height: 8)
                        Text(isRecording ? "Recording · \(hkdWhole(month.totalCents)) this month" : "Not recording")
                            .monospacedDigit()
                    }
                    .font(.footnote.weight(.semibold))
                    if isRecording, month.totalCents > 0 {
                        CategoryBar(parts: month.byCategory, width: 150)
                    }
                }
                Spacer()
                Image("CentreGlyph")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 30, height: 30)
                    .opacity(0.9)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(color.ink)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .modifier(CardFrame(size: size))
        .background(color.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.18), radius: 12, y: 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        var parts = [label]
        if let type = cardTypeLabel(paymentType) { parts.append(type) }
        parts.append(isRecording ? "Recording, \(hkd(month.totalCents)) this month" : "Not recording")
        return parts.joined(separator: ", ")
    }
}

// A fixed size in a stack, otherwise full width at a card's proportions.
private struct CardFrame: ViewModifier {
    let size: CGSize?

    func body(content: Content) -> some View {
        if let size {
            content.frame(width: size.width, height: size.height)
        } else {
            content
                .frame(maxWidth: .infinity)
                .aspectRatio(1.586, contentMode: .fit)
        }
    }
}

// A thin solid bar split by category colour.
struct CategoryBar: View {
    let parts: [(category: String, cents: Int)]
    var width: CGFloat = 150
    var height: CGFloat = 5
    // Stretch to the available width instead of a fixed one.
    var fills = false

    var body: some View {
        if fills {
            GeometryReader { proxy in bar(width: proxy.size.width) }
                .frame(height: height)
        } else {
            bar(width: width)
        }
    }

    private func bar(width: CGFloat) -> some View {
        let total = max(parts.reduce(0) { $0 + $1.cents }, 1)
        return HStack(spacing: 2) {
            ForEach(parts, id: \.category) { part in
                categoryColor(part.category)
                    .frame(width: max(3, (width - CGFloat(parts.count - 1) * 2) * CGFloat(part.cents) / CGFloat(total)))
            }
        }
        .frame(width: width, height: height, alignment: .leading)
        .clipShape(Capsule())
    }
}
