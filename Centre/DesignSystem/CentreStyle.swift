import SwiftUI

// Centre's look: the Centre Board (Design/CentreBoard/README.md).
// - Ink (Color.primary): main buttons, the tab bar, anything selected.
//   It is the app-wide tint.
// - Blue (AccentColor): only tappable text in settings-style lists.
//   Those screens opt in with .settingsTint().
// - Green (Color.moneyOwed): money you're owed. Color.centreGreen is the
//   logo green, also used for small links ("View breakdown", "See all").
// - Red (Color.moneyOwe): money you owe, and delete.
// - No gradients except the Centre logo. Category colours are flat.
// - Money: .monospacedDigit(), and always words with the colour.

extension Color {
    static let centreBackground = Color(.systemGroupedBackground)
    static let centreCard = Color(.secondarySystemGroupedBackground)
    // Brand green (Color.centreGreen) comes from the CentreGreen asset;
    // use it for the logo, rings and small links only.
    static let centreGreenLight = Color(red: 0x84 / 255, green: 0xE0 / 255, blue: 0x73 / 255)
    static let centreGreenDark = Color(red: 0x1D / 255, green: 0x9A / 255, blue: 0x50 / 255)
}

// Black pill (white in dark mode).
struct CentrePrimaryButtonStyle: ButtonStyle {
    var fullWidth = true

    func makeBody(configuration: Configuration) -> some View {
        Label(configuration: configuration, fullWidth: fullWidth)
    }

    // Greyed out while disabled, so it doesn't look tappable.
    private struct Label: View {
        let configuration: Configuration
        let fullWidth: Bool

        @Environment(\.isEnabled)
        private var isEnabled

        var body: some View {
            configuration.label
                .font(.headline)
                .foregroundStyle(isEnabled ? Color(.systemBackground) : Color.secondary)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .padding(.horizontal, 24)
                .frame(minHeight: 56)
                .background(isEnabled ? Color.primary : Color(.systemGray5), in: Capsule())
                .opacity(configuration.isPressed ? 0.75 : 1)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.snappy(duration: 0.15), value: configuration.isPressed)
        }
    }
}

// Small pills: black ("Mark paid") and grey ("Remind").
struct CentreSmallButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }
    var kind: Kind = .primary

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(background, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }

    private var foreground: Color {
        switch kind {
        case .primary: Color(.systemBackground)
        case .secondary: .primary
        }
    }

    private var background: Color {
        switch kind {
        case .primary: .primary
        case .secondary: Color(.tertiarySystemFill)
        }
    }
}

extension ButtonStyle where Self == CentrePrimaryButtonStyle {
    static var centrePrimary: CentrePrimaryButtonStyle { CentrePrimaryButtonStyle() }
    static var centrePrimaryCompact: CentrePrimaryButtonStyle { CentrePrimaryButtonStyle(fullWidth: false) }
}

extension ButtonStyle where Self == CentreSmallButtonStyle {
    static var centreSmall: CentreSmallButtonStyle { CentreSmallButtonStyle() }
    static var centreSmallSecondary: CentreSmallButtonStyle { CentreSmallButtonStyle(kind: .secondary) }
}

extension View {
    // Settings-style lists (Control panel and its pages) use blue for
    // tappable text. Everywhere else stays ink.
    func settingsTint() -> some View {
        tint(.accentColor)
    }
}

// A category's icon: a flat rounded square in its colour, white symbol.
struct CategoryIcon: View {
    let category: String
    var size: CGFloat = 40

    // A payment still waiting for details: a grey pin.
    private var needsDetails: Bool { category == "Needs details" }

    var body: some View {
        Image(systemName: needsDetails ? "mappin" : categorySymbol(category))
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(needsDetails ? Color.secondary : Color.white)
            .frame(width: size, height: size)
            .background(
                needsDetails ? Color(.tertiarySystemFill) : categoryColor(category),
                in: RoundedRectangle(cornerRadius: size * 0.325, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}

// White rounded card.
struct CentreCard: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

extension View {
    func centreCard(padding: CGFloat = 16) -> some View {
        modifier(CentreCard(padding: padding))
    }
}

// Symbol in a soft tinted circle.
struct IconBadge: View {
    let systemName: String
    let tint: Color
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.15), in: Circle())
            .accessibilityHidden(true)
    }
}

// Number in a black circle, for steps.
struct StepNumber: View {
    let number: Int

    var body: some View {
        Text("\(number)")
            .font(.subheadline.bold())
            .foregroundStyle(Color(.systemBackground))
            .frame(width: 26, height: 26)
            .background(Color.primary, in: Circle())
            .accessibilityHidden(true)
    }
}

// Segmented progress, e.g. step 3 of 5.
struct StepProgressBar: View {
    let current: Int
    let total: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<total, id: \.self) { index in
                Capsule()
                    .fill(index < current ? Color.primary : Color(.systemFill))
                    .frame(height: 4)
            }
        }
        .animation(.smooth, value: current)
        .accessibilityElement()
        .accessibilityLabel("Step \(current) of \(total)")
    }
}

// Round white back button.
struct CircleBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(Color.centreCard, in: Circle())
        }
        .accessibilityLabel("Back")
    }
}

// The Centre logo, drawn like the app icon: a pale track, a green arc
// that starts at the top right and runs anticlockwise, and a white dot
// at its head. progress 1 is the icon; animate 0 → 1 to draw it.
struct CentreRing: View, Animatable {
    var progress: Double = 1
    var size: CGFloat = 60

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private static let start = 310.0 // where the arc begins (degrees, clockwise from 3 o'clock)
    private static let sweep = 265.0 // ends at 45°, bottom right, where the dot sits

    var body: some View {
        let line = size * 0.18
        let radius = (size - line) / 2
        let clamped = min(max(progress, 0), 1)
        let head = Self.start - Self.sweep * clamped
        let headRadians = head * .pi / 180
        let dot = line * 0.92

        ZStack {
            Circle()
                .stroke(Color.centreGreen.opacity(0.22), lineWidth: line)
            Circle()
                .trim(from: head / 360, to: Self.start / 360)
                .stroke(
                    LinearGradient(colors: [.centreGreenLight, .centreGreenDark],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    style: StrokeStyle(lineWidth: line, lineCap: .round)
                )
            Circle()
                .fill(.white)
                .overlay(Circle().stroke(Color.centreGreenDark, lineWidth: line * 0.08))
                .frame(width: dot, height: dot)
                .shadow(color: .black.opacity(0.18), radius: line * 0.12, y: line * 0.06)
                .offset(x: radius * cos(headRadians), y: radius * sin(headRadians))
                .opacity(clamped > 0.02 ? 1 : 0)
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// The logo in its soft green tile, like the app icon.
struct CentreMark: View {
    var size: CGFloat = 60
    var progress: Double = 1

    var body: some View {
        CentreRing(progress: progress, size: size * 0.7)
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: [Color.centreGreen.opacity(0.08), Color.centreGreen.opacity(0.16)],
                               startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}
