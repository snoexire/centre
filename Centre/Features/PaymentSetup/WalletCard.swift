import SwiftUI

// Flat greyscale card colours (no gradients), free for everyone. Black,
// slate and silver are given out in turn; anyone can pick any of the six.
enum CardColor: String, CaseIterable, Identifiable {
    case black, charcoal, slate, grey, silver, white

    var id: String { rawValue }

    static let automatic: [CardColor] = [.black, .slate, .silver]

    var name: String { rawValue.capitalized }

    // Read out by VoiceOver in the colour list.
    var accessibilityName: String {
        switch self {
        case .black: "Black"
        case .charcoal: "Charcoal, very dark grey"
        case .slate: "Slate, dark grey"
        case .grey: "Grey, mid grey"
        case .silver: "Silver, light grey"
        case .white: "White"
        }
    }

    // Evenly spaced from near-black to near-white.
    var fill: Color {
        let level: Double = switch self {
        case .black: 0x11
        case .charcoal: 0x40
        case .slate: 0x6F
        case .grey: 0x9E
        case .silver: 0xCD
        case .white: 0xFC
        }
        return Color(red: level / 255, green: level / 255, blue: level / 255)
    }

    // Grey, silver and white are light enough to need dark text.
    var isLight: Bool { self == .grey || self == .silver || self == .white }

    // Text and icons on the card: dark on light cards, white on the rest.
    var ink: Color { isLight ? Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x11 / 255) : .white }

    // A saved colour, including names from before cards were greyscale
    // (each mapped to the nearest grey by lightness). Unknown names map to
    // black; an empty name means no colour was saved yet.
    init?(saved name: String) {
        if let color = CardColor(rawValue: name) {
            self = color
            return
        }
        switch name {
        case "": return nil
        case "graphite": self = .black
        case "navy", "forest", "plum": self = .charcoal
        default: self = .black
        }
    }

    // The automatic colour used least by these cards, first in order on a tie.
    static func leastUsed(by sources: [PaymentSourceSettings]) -> CardColor {
        let used = sources.compactMap { CardColor(saved: $0.colorName) }
        return automatic.min { a, b in
            used.filter { $0 == a }.count < used.filter { $0 == b }.count
        } ?? .black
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
                        .background(color.ink.opacity(0.14), in: Capsule())
                }
            }
            Spacer()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isRecording ? Color(red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255) : color.ink.opacity(0.45))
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
                .strokeBorder(color.isLight ? Color.black.opacity(0.10) : Color.white.opacity(0.12), lineWidth: 0.5)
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
