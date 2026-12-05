import SwiftUI

// The Spending card's budget ring (Centre Board, RingCompare option A).
// A full circle from the top, filling clockwise.
// - Under budget: pale green track, green fill with an angular gradient,
//   white dot with a green outline at the end.
// - Over budget: the whole ring is flat dark red and the overspend fills
//   again from the top in flat light red, with the dot at its end.
struct BudgetRing: View, Animatable {
    // Spent ÷ budget. 1 is exactly on budget; 1.27 is 27 % over.
    var progress: Double
    // 0 shows the green ring, 1 the red one; in between they cross-fade.
    var redness: Double
    var size: CGFloat = 112
    // Pressed and held: the dot grows with a halo.
    var isHighlighted = false

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(progress, redness) }
        set {
            progress = newValue.first
            redness = newValue.second
        }
    }

    static let greenLight = Color(red: 0x84 / 255, green: 0xE0 / 255, blue: 0x73 / 255)
    static let greenDark = Color(red: 0x1D / 255, green: 0x9A / 255, blue: 0x50 / 255)
    static let greenTrack = Color(red: 0x34 / 255, green: 0xB8 / 255, blue: 0x5C / 255).opacity(0.2)
    static let redDark = Color(red: 0xA4 / 255, green: 0x16 / 255, blue: 0x1A / 255)
    static let redLight = Color(red: 0xFF / 255, green: 0x5A / 255, blue: 0x4F / 255)

    var body: some View {
        let state = BudgetRingState(progress: progress)
        let line = size * 0.14
        let radius = (size - line) / 2
        let dotFraction = redness > 0.5 ? state.overFill : state.greenFill

        ZStack {
            // Green ring
            ZStack {
                Circle().stroke(Self.greenTrack, lineWidth: line)
                if state.greenFill > 0 {
                    Circle()
                        .trim(from: 0, to: state.greenFill)
                        .stroke(
                            AngularGradient(
                                colors: [Self.greenLight, Self.greenDark],
                                center: .center,
                                startAngle: .degrees(0),
                                endAngle: .degrees(360 * max(state.greenFill, 0.01))
                            ),
                            style: StrokeStyle(lineWidth: line, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                }
            }
            .opacity(1 - redness)
            .padding(line / 2)

            // Red ring: flat dark red, the overspend in flat light red.
            ZStack {
                Circle().stroke(Self.redDark, lineWidth: line)
                if state.overFill > 0 {
                    Circle()
                        .trim(from: 0, to: state.overFill)
                        .stroke(Self.redLight, style: StrokeStyle(lineWidth: line, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            .opacity(redness)
            // A stroke is centred on the circle's edge; inset by half a line
            // so the ring's centre line is at `radius`, where the dot sits.
            .padding(line / 2)

            dot(radius: radius, line: line, at: dotFraction)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func dot(radius: CGFloat, line: CGFloat, at fraction: Double) -> some View {
        let angle = (fraction * 360 - 90) * .pi / 180
        let outline = redness > 0.5 ? Self.redLight : Self.greenDark
        let diameter = line * (isHighlighted ? 1.2 : 0.97)
        return ZStack {
            if isHighlighted {
                Circle()
                    .stroke(outline.opacity(0.3), lineWidth: line * 0.36)
                    .frame(width: line * 1.57, height: line * 1.57)
            }
            Circle()
                .fill(.white)
                .overlay(Circle().stroke(outline, lineWidth: line * 0.1))
                .frame(width: diameter, height: diameter)
                .shadow(color: .black.opacity(0.18), radius: line * 0.12, y: line * 0.06)
        }
        .offset(x: radius * cos(angle), y: radius * sin(angle))
    }
}

// Where the ring is for a given progress. Pure maths, so it is tested.
nonisolated struct BudgetRingState: Equatable {
    // How much of the circle is green (0…1).
    let greenFill: Double
    // How much of the circle the overspend covers (0…1; full at 2× budget).
    let overFill: Double

    var isOver: Bool { overFill > 0 }

    init(progress: Double) {
        let value = progress.isFinite ? max(progress, 0) : 0
        greenFill = min(value, 1)
        overFill = min(max(value - 1, 0), 1)
    }
}
