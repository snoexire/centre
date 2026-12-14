import SwiftUI

// MARK: - Animations

// Payments arrive one after another: the notification updates, the
// budget counts down and the ring moves. Loops while on screen.
struct WelcomeIllustration: View {
    private struct Sample {
        let amount: Int
        let place: String
    }

    private static let samples = [
        Sample(amount: 3800, place: "Mong Kok"),
        Sample(amount: 3250, place: "Morningside Canteen"),
        Sample(amount: 1280, place: "MTR"),
        Sample(amount: 6250, place: "Festival Walk")
    ]
    private static let budget = 120_000
    private static let startLeft = 96_000

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    @State private var shown = false
    @State private var floating = false
    @State private var index = 0
    @State private var left = WelcomeIllustration.startLeft
    @State private var ringProgress = 0.0

    var body: some View {
        ZStack {
            notification
                .modifier(Entrance(index: 0, shown: shown, floating: floating, rotation: -2))
                .offset(x: -6, y: -120)
            budgetCard
                .modifier(Entrance(index: 1, shown: shown, floating: floating, rotation: 3))
                .offset(x: 62, y: 20)
            pill(icon: "tram.fill", iconTint: .orange, text: "Octopus · HK$12.80", dark: true)
                .modifier(Entrance(index: 2, shown: shown, floating: floating, rotation: -4))
                .offset(x: -78, y: 0)
            pill(icon: "creditcard.fill", iconTint: .primary, text: "Apple Pay · HK$62.50", dark: false)
                .modifier(Entrance(index: 3, shown: shown, floating: floating, rotation: 2))
                .offset(x: -14, y: 96)
        }
        .frame(height: 340)
        .accessibilityElement()
        .accessibilityLabel("Each payment shows up as a Centre notification, and your budget counts down.")
        .task { await play() }
    }

    private func play() async {
        shown = true
        let target = Double(left) / Double(Self.budget)
        if reduceMotion {
            ringProgress = target
            return
        }
        withAnimation(.easeOut(duration: 1.2).delay(0.3)) { ringProgress = target }
        withAnimation(.easeInOut(duration: 3).repeatForever(autoreverses: true).delay(1)) { floating = true }

        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled else { return }
            let next = (index + 1) % Self.samples.count
            withAnimation(.spring(duration: 0.6, bounce: 0.25)) {
                index = next
                left = next == 0 ? Self.startLeft : left - Self.samples[next].amount
                ringProgress = Double(left) / Double(Self.budget)
            }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.4)
        }
    }

    private var notification: some View {
        let sample = Self.samples[index]
        return HStack(spacing: 12) {
            CentreMark(size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text("Centre").font(.subheadline.weight(.semibold))
                Text("Recorded \(hkd(sample.amount)) · \(sample.place)")
                    .font(.subheadline)
                    .lineLimit(1)
                Text("\(hkd(left)) left this month")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .id(index)
            .transition(.push(from: .bottom).combined(with: .opacity))
            Spacer(minLength: 0)
        }
        .overlay(alignment: .topTrailing) {
            Text("now").font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 300)
        .clipped()
        .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
    }

    private var budgetCard: some View {
        VStack(spacing: 4) {
            CentreRing(progress: ringProgress, size: 104)
            Text(hkd(left))
                .font(.title2.bold())
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
            Text("left this month").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(18)
        .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
    }

    private func pill(icon: String, iconTint: Color, text: String, dark: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundStyle(dark ? Color.white : Color(.systemBackground))
                .frame(width: 28, height: 28)
                .background(iconTint, in: Circle())
            Text(text)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(dark ? Color(.systemBackground) : .primary)
        }
        .padding(.leading, 6)
        .padding(.trailing, 14)
        .frame(height: 40)
        .background(dark ? Color.primary : Color.centreCard, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}

// Each card slides up in turn, then drifts gently.
private struct Entrance: ViewModifier {
    let index: Int
    let shown: Bool
    let floating: Bool
    let rotation: Double

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(rotation))
            .offset(y: floating ? (index.isMultiple(of: 2) ? -5 : 5) : 0)
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 40)
            .scaleEffect(shown ? 1 : 0.9)
            .animation(.spring(duration: 0.7, bounce: 0.3).delay(0.15 * Double(index)), value: shown)
    }
}

// The logo draws itself, the dot riding round to its place.
struct DoneMark: View {
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    @State private var drawn = false

    var body: some View {
        CentreMark(size: 112, progress: drawn ? 1 : 0)
            .scaleEffect(drawn ? 1 : 0.9)
            .onAppear {
                if reduceMotion {
                    drawn = true
                } else {
                    withAnimation(.spring(duration: 1.1, bounce: 0.2).delay(0.25)) { drawn = true }
                }
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            }
    }
}

// MARK: - Automation demo

// A looping picture of the Shortcuts screens: tap the automation, choose
// Run Immediately, turn off Notify When Run (otherwise Shortcuts shows its
// own banner in the Dynamic Island; Centre sends its own notification).
// The pulse shows what to tap.
struct AutomationDemo: View {
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    @State private var phase = 0 // 0 list · 1 detail · 2 Run Immediately · 3 Notify off

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                if phase == 0 {
                    list.transition(.push(from: .leading))
                } else {
                    detail.transition(.push(from: .trailing))
                }
            }
            .frame(height: 236, alignment: .top)
            .frame(maxWidth: .infinity)
            .clipped()
            .background(Color(.systemGroupedBackground).opacity(0.6))
            .background(Color.centreCard)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color(.separator), lineWidth: 0.5))
            .accessibilityHidden(true)

            VStack(spacing: 0) {
                caption(1, "Tap **Record Payment in Centre**", active: phase == 0)
                Divider().padding(.leading, 40)
                caption(2, "Choose **Run Immediately**", active: phase == 1)
                Divider().padding(.leading, 40)
                caption(3, "Turn off **Notify When Run**", active: phase >= 2)
            }
            .centreCard()
        }
        .task { await play() }
    }

    private func play() async {
        if reduceMotion {
            phase = 3
            return
        }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(phase == 3 ? 2.4 : 1.8))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.45)) { phase = (phase + 1) % 4 }
        }
    }

    private func caption(_ number: Int, _ text: LocalizedStringKey, active: Bool) -> some View {
        HStack(spacing: 14) {
            StepNumber(number: number)
            Text(text)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .opacity(active || reduceMotion ? 1 : 0.45)
        .animation(.smooth, value: active)
    }

    // Shortcuts › Automation list.
    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Automation").font(.title2.bold()).padding(.horizontal, 16).padding(.top, 18)
            Text("Personal").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 16)
            HStack(spacing: 12) {
                Image(systemName: "wallet.pass.fill")
                    .font(.body)
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.black, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("When I tap any card").font(.subheadline.weight(.semibold))
                    Text("Record Payment in Centre").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .modifier(TapPulse(active: phase == 0))
            .padding(.horizontal, 12)
            Spacer(minLength: 0)
        }
    }

    // The automation's settings.
    private var detail: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Automation", systemImage: "chevron.left").font(.subheadline).foregroundStyle(.blue)
                Spacer()
                Text("Done").font(.subheadline.weight(.semibold)).foregroundStyle(.blue)
            }
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 16)
            .padding(.top, 16)

            VStack(spacing: 0) {
                option("Run After Confirmation", checked: phase < 2)
                Divider().padding(.leading, 14)
                option("Run Immediately", checked: phase >= 2)
                    .modifier(TapPulse(active: phase == 1))
            }
            .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 12)

            HStack {
                Text("Notify When Run").font(.subheadline)
                Spacer()
                Capsule()
                    .fill(phase >= 3 ? Color(.systemGray4) : Color.green)
                    .frame(width: 46, height: 28)
                    .overlay(alignment: phase >= 3 ? .leading : .trailing) { Circle().fill(.white).padding(2) }
            }
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .modifier(TapPulse(active: phase == 2))
            .padding(.horizontal, 12)
            Spacer(minLength: 0)
        }
    }

    private func option(_ title: String, checked: Bool) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            if checked {
                Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(.blue)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
    }
}

// A ring that pulses around whatever to tap next.
private struct TapPulse: ViewModifier {
    let active: Bool
    var calm = false

    @State private var pulse = false

    func body(content: Content) -> some View {
        content.overlay {
            if active {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.blue, lineWidth: 2)
                    .scaleEffect(pulse && !calm ? 1.04 : 1)
                    .opacity(pulse ? 0.25 : 0.9)
                    .onAppear {
                        withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { pulse = true }
                    }
                    .onDisappear { pulse = false }
            }
        }
    }
}
