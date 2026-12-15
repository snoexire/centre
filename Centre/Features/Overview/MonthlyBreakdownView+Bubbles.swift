import SwiftUI

// Packed bubbles, one per place: size by amount, name and amount inside.
// They only bob gently (about 3 pt), each on its own slow timing.
struct PlaceBubbles: View {
    let places: [PlaceRanking.Place]
    let colorIndex: (PlaceRanking.Place) -> Int?
    let onTap: (PlaceRanking.Place) -> Void

    var body: some View {
        GeometryReader { proxy in
            // Shrink each bubble a little after fitting so neighbours keep a
            // clear gap even while each bobs on its own timing.
            let layout = BubblePacker.fit(
                BubblePacker.pack(places.map { Double($0.cents) }),
                width: proxy.size.width - 8, height: proxy.size.height - 8
            ).map { BubblePacker.Bubble(x: $0.x, y: $0.y, r: max($0.r - 5, 10)) }
            ZStack(alignment: .topLeading) {
                ForEach(Array(zip(places, layout).enumerated()), id: \.element.0.id) { index, pair in
                    let (place, bubble) = pair
                    BubbleView(place: place, radius: bubble.r, colorIndex: colorIndex(place), order: index)
                        .position(x: bubble.x + 4, y: bubble.y + 4)
                        .onTapGesture { onTap(place) }
                }
            }
        }
    }
}

private struct BubbleView: View {
    let place: PlaceRanking.Place
    let radius: Double
    let colorIndex: Int?
    let order: Int

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    @State private var up = false

    var body: some View {
        let diameter = radius * 2
        // Text follows the bubble but is capped, and stays 12 pt from the edge.
        let nameSize = min(max(radius * 0.24, 9), 15)
        let amountSize = min(max(radius * 0.27, 10), 16)
        VStack(spacing: 2) {
            Text(place.name)
                .font(.system(size: nameSize, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
            Text(hkdWhole(place.cents))
                .font(.system(size: amountSize, weight: .semibold))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
        .foregroundStyle(colorIndex.map { PlaceColors.ink($0) } ?? Color.secondary)
        // At least 12 pt clear of the edge: the text box is the square
        // inside the circle, less 12 pt each side.
        .frame(width: max((diameter - 24) * 0.707, 20), height: max((diameter - 24) * 0.707, 20))
        .frame(width: diameter, height: diameter)
        .background(colorIndex.map { PlaceColors.fill($0) } ?? Color.gray.opacity(0.16), in: Circle())
        .contentShape(Circle())
        // Up and down only, no drifting.
        .offset(y: up ? -3 : 0)
        .onAppear {
            guard !reduceMotion else { return }
            // 4 to 6 seconds for a full bob, each bubble a little different.
            let period = 4 + Double(order % 4) * 0.6
            withAnimation(.easeInOut(duration: period / 2).repeatForever(autoreverses: true).delay(Double(order) * 0.7)) {
                up = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
