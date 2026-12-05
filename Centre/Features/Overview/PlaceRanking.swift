import SwiftUI

// Places for the breakdown's Places view: where the money went, ranked.
enum PlaceRanking {
    struct Place: Identifiable, Equatable {
        var id: String { name }
        let name: String
        let cents: Int
        let count: Int
        // MTR fares count as trips, everything else as visits.
        let isTransit: Bool

        // "14 visits · about HK$37 each", "22 trips", "1 visit".
        var detail: String {
            let noun = isTransit ? (count == 1 ? "trip" : "trips") : (count == 1 ? "visit" : "visits")
            guard count > 1, !isTransit else { return "\(count) \(noun)" }
            return "\(count) \(noun) · about \(hkdWhole(cents / count)) each"
        }
    }

    // The short name for where a payment was:
    // a named shop ("Social Corner", "Keeta", "MTR"), else its campus place
    // ("MC Canteen"), else "Somewhere else".
    static func name(for merchant: String) -> String {
        let recipient = ExpensePlaceAnnotation.merchant(in: merchant)
            .trimmingCharacters(in: .whitespaces)
        if !recipient.isEmpty, recipient != "Octopus purchase" {
            return recipient
        }
        if let place = ExpensePlaceAnnotation.place(in: merchant) {
            let parts = place.components(separatedBy: " — ")
            if parts.count == 2 { return "\(parts[0]) \(parts[1])" }
            return place
        }
        return "Somewhere else"
    }

    // Every place, biggest first.
    static func rank(_ payments: [(merchant: String, cents: Int)]) -> [Place] {
        var totals: [String: (cents: Int, count: Int)] = [:]
        for payment in payments {
            let key = name(for: payment.merchant)
            totals[key, default: (0, 0)].cents += payment.cents
            totals[key, default: (0, 0)].count += 1
        }
        return totals
            .map { Place(name: $0.key, cents: $0.value.cents, count: $0.value.count, isTransit: $0.key == "MTR") }
            .sorted { $0.cents == $1.cents ? $0.name < $1.name : $0.cents > $1.cents }
    }

    // At most eight bubbles: the top seven places, then "Other" for the rest.
    static func bubbles(from places: [Place], limit: Int = 8) -> [Place] {
        guard places.count > limit else { return places }
        let top = Array(places.prefix(limit - 1))
        let rest = places.dropFirst(limit - 1)
        return top + [Place(name: "Other",
                            cents: rest.reduce(0) { $0 + $1.cents },
                            count: rest.reduce(0) { $0 + $1.count },
                            isTransit: false)]
    }
}

// The eight pastel bubble colours, in order, repeating:
// orange, blue, green, pink, teal, purple, yellow, indigo.
enum PlaceColors {
    private static let fills: [(Double, Double, Double)] = [
        (255, 159, 10), (10, 132, 255), (52, 199, 89), (255, 55, 95),
        (48, 176, 199), (191, 90, 242), (255, 204, 0), (88, 86, 214)
    ]
    // Deeper shades for text: light mode, then dark mode.
    private static let inkLight: [UInt32] = [0xA35400, 0x0050B3, 0x1C7334, 0xB0123A, 0x0B6A7C, 0x7B2FB0, 0x8A6A00, 0x3A38A8]
    private static let inkDark: [UInt32] = [0xFFB54D, 0x64A8FF, 0x5EDC7E, 0xFF7A95, 0x5FD3E8, 0xD79BFA, 0xFFD84D, 0x9D9BFF]

    static let count = 8

    // The bubble fill: the colour at about 16 %.
    static func fill(_ index: Int) -> Color {
        let rgb = fills[index % count]
        return Color(red: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255).opacity(0.16)
    }

    // Text in a deeper shade of the same colour, for light or dark.
    static func ink(_ index: Int) -> Color {
        Color(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? inkDark[index % count] : inkLight[index % count]
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

// Packs circles tightly without overlapping: biggest in the middle, each
// next one in the free spot closest to the centre. Sizes are by area.
nonisolated enum BubblePacker {
    struct Bubble: Equatable {
        var x: Double
        var y: Double
        var r: Double
    }

    static func pack(_ values: [Double], gap: Double = 4) -> [Bubble] {
        let radii = values.map { sqrt(max($0, 0.0001)) }
        var placed: [Bubble] = []
        for (index, r) in radii.enumerated() {
            if index == 0 {
                placed.append(Bubble(x: 0, y: 0, r: r))
                continue
            }
            var best: Bubble?
            var bestDistance = Double.infinity
            // Spots touching one bubble, every 10°.
            for other in placed {
                for step in 0..<36 {
                    let angle = Double(step) * .pi / 18
                    let d = other.r + r + gap
                    let candidate = Bubble(x: other.x + d * cos(angle), y: other.y + d * sin(angle), r: r)
                    if fits(candidate, placed, gap: gap) {
                        let distance = hypot(candidate.x, candidate.y * 1.15)
                        if distance < bestDistance {
                            bestDistance = distance
                            best = candidate
                        }
                    }
                }
            }
            // Spots touching two bubbles at once: the tightest.
            for i in placed.indices {
                for j in placed.indices where j > i {
                    for candidate in tangentSpots(placed[i], placed[j], r: r, gap: gap)
                    where fits(candidate, placed, gap: gap) {
                        let distance = hypot(candidate.x, candidate.y * 1.15)
                        if distance < bestDistance {
                            bestDistance = distance
                            best = candidate
                        }
                    }
                }
            }
            placed.append(best ?? Bubble(x: 0, y: Double(index) * 3 * r, r: r))
        }
        return placed
    }

    // Scales and centres the bubbles to fit a width × height area.
    static func fit(_ bubbles: [Bubble], width: Double, height: Double) -> [Bubble] {
        guard !bubbles.isEmpty else { return [] }
        let minX = bubbles.map { $0.x - $0.r }.min()!, maxX = bubbles.map { $0.x + $0.r }.max()!
        let minY = bubbles.map { $0.y - $0.r }.min()!, maxY = bubbles.map { $0.y + $0.r }.max()!
        let scale = min(width / max(maxX - minX, 1), height / max(maxY - minY, 1))
        let offsetX = (width - (maxX - minX) * scale) / 2
        let offsetY = (height - (maxY - minY) * scale) / 2
        return bubbles.map {
            Bubble(x: ($0.x - minX) * scale + offsetX, y: ($0.y - minY) * scale + offsetY, r: $0.r * scale)
        }
    }

    static func overlaps(_ bubbles: [Bubble], tolerance: Double = 0.5) -> Bool {
        for i in bubbles.indices {
            for j in bubbles.indices where j > i {
                let a = bubbles[i], b = bubbles[j]
                if hypot(a.x - b.x, a.y - b.y) < a.r + b.r - tolerance { return true }
            }
        }
        return false
    }

    private static func fits(_ candidate: Bubble, _ placed: [Bubble], gap: Double) -> Bool {
        placed.allSatisfy { hypot($0.x - candidate.x, $0.y - candidate.y) >= $0.r + candidate.r + gap - 0.001 }
    }

    // Centres where a circle of radius r touches both a and b.
    private static func tangentSpots(_ a: Bubble, _ b: Bubble, r: Double, gap: Double) -> [Bubble] {
        let ra = a.r + r + gap, rb = b.r + r + gap
        let dx = b.x - a.x, dy = b.y - a.y
        let d = hypot(dx, dy)
        guard d > 0, d <= ra + rb, d >= abs(ra - rb) else { return [] }
        let along = (ra * ra - rb * rb + d * d) / (2 * d)
        let h = sqrt(max(ra * ra - along * along, 0))
        let mx = a.x + along * dx / d, my = a.y + along * dy / d
        return [
            Bubble(x: mx + h * dy / d, y: my - h * dx / d, r: r),
            Bubble(x: mx - h * dy / d, y: my + h * dx / d, r: r)
        ]
    }
}
