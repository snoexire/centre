import SwiftUI

// Split's own palette: ribbons on sky blue, yellow coins.
extension Color {
    static let splitSky = Color(red: 0.90, green: 0.95, blue: 0.99)
    static let splitInk = Color(red: 0.05, green: 0.08, blue: 0.11)
    static let splitBlue = Color(red: 0.0, green: 0.34, blue: 0.89)
    static let splitTeal = Color(red: 0.0, green: 0.83, blue: 0.79)
    static let splitPink = Color(red: 1.0, green: 0.78, blue: 0.85)
    static let splitRose = Color(red: 0.94, green: 0.26, blue: 0.42)
    static let splitCoin = Color(red: 1.0, green: 0.92, blue: 0.2)
}

// One payment branching into shares: a black ribbon splits into pink and
// blue, and coins travel along them. Still when Reduce Motion is on.
struct SplitRibbons: View {
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                draw(in: &context, size: size, time: time)
            }
        }
        .background(Color.splitSky)
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, time: Double) {
        let w = size.width, h = size.height
        let band = h * 0.16
        let fork = CGPoint(x: w * 0.22, y: h * 0.5)

        // Soft white arcs behind.
        for (centre, radius) in [(CGPoint(x: -w * 0.05, y: -h * 0.35), h * 0.75),
                                 (CGPoint(x: w * 1.05, y: h * 1.35), h * 0.85)] {
            let circle = Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius,
                                                width: radius * 2, height: radius * 2))
            context.stroke(circle, with: .color(.white), lineWidth: band * 0.9)
        }

        var pink = Path()
        pink.move(to: fork)
        pink.addCurve(to: CGPoint(x: w * 0.6, y: h * 0.24),
                      control1: CGPoint(x: w * 0.38, y: h * 0.5),
                      control2: CGPoint(x: w * 0.42, y: h * 0.24))
        pink.addLine(to: CGPoint(x: w * 1.1, y: h * 0.24))

        var blue = Path()
        blue.move(to: fork)
        blue.addCurve(to: CGPoint(x: w * 0.6, y: h * 0.76),
                      control1: CGPoint(x: w * 0.38, y: h * 0.5),
                      control2: CGPoint(x: w * 0.42, y: h * 0.76))
        blue.addLine(to: CGPoint(x: w * 1.1, y: h * 0.76))

        var ink = Path()
        ink.move(to: CGPoint(x: -w * 0.1, y: h * 0.5))
        ink.addLine(to: fork)

        let style = StrokeStyle(lineWidth: band, lineCap: .butt)
        context.stroke(pink, with: .linearGradient(
            Gradient(colors: [.splitPink, .splitRose]),
            startPoint: CGPoint(x: w * 0.3, y: h * 0.45),
            endPoint: CGPoint(x: w * 0.55, y: h * 0.24)), style: style)
        context.stroke(blue, with: .color(.splitBlue), style: style)
        context.stroke(blue.trimmedPath(from: 0.62, to: 0.74), with: .color(.splitTeal), style: style)
        context.stroke(ink, with: .color(.splitInk), style: StrokeStyle(lineWidth: band, lineCap: .round))

        // Coins: one waiting at the start, one riding each branch.
        coin(at: CGPoint(x: w * 0.09, y: h * 0.5), size: band, in: &context)
        for (path, offset) in [(pink, 0.0), (blue, 0.5)] {
            let t = (time * 0.18 + offset).truncatingRemainder(dividingBy: 1)
            let progress = 0.08 + t * 0.8
            if let point = path.trimmedPath(from: 0, to: progress).currentPoint {
                coin(at: point, size: band, in: &context)
            }
        }
    }

    private func coin(at point: CGPoint, size: CGFloat, in context: inout GraphicsContext) {
        let r = size * 0.55
        context.fill(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                     with: .color(.splitCoin))
        context.draw(Text("$").font(.system(size: r, weight: .bold)).foregroundStyle(Color.splitInk), at: point)
    }
}

// Blue pill used for Split's main actions.
struct SplitButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 24)
            .frame(minHeight: 52)
            .background(Color.splitBlue, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
