import SwiftUI

// A payment row you can tap to open or hold to start selecting.
// The list plays the haptics, so they still play when this row is
// swapped for a selectable one mid-hold.
struct HoldToSelectRow<Label: View>: View {
    let onOpen: () -> Void
    let onHold: () -> Void
    @ViewBuilder let label: Label

    // Set by the hold, so lifting the finger doesn't also open the payment.
    @State private var held = false

    var body: some View {
        Button {
            if held {
                held = false
                return
            }
            onOpen()
        } label: {
            label.contentShape(Rectangle())
        }
        .tint(.primary)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.4).onEnded { _ in
                held = true
                onHold()
            }
        )
        .onAppear { held = false }
        .accessibilityAction(named: "Select") { onHold() }
    }
}

// "3 · HK$81.90" in the Select bottom bar: a black Centre pill (white in
// dark mode), not the toolbar's glass.
struct SelectionCountPill: View {
    let count: Int
    let cents: Int

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            if count > 0 {
                stack
            }
            Text(count == 0 ? "Select payments" : "\(count) · \(hkd(cents))")
                .contentTransition(.numericText(value: Double(count)))
        }
        .font(.footnote.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(count == 0 ? Color.secondary : Color(.systemBackground))
        .padding(.leading, count == 0 ? 14 : 8)
        .padding(.trailing, 14)
        .frame(minHeight: 36)
        .background(count == 0 ? Color(.tertiarySystemFill) : Color.primary, in: Capsule())
        .fixedSize()
        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.7), value: count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count == 0 ? "Select payments" : "\(count) selected, \(hkd(cents))")
    }

    // The last three payments gathered, as a little stack of cards. Each
    // new one flies in from above and lands on top.
    private var stack: some View {
        ZStack {
            ForEach(max(0, count - 3)..<count, id: \.self) { index in
                let depth = count - 1 - index
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Color(.systemBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.25), lineWidth: 0.5)
                    )
                    .frame(width: 18, height: 13)
                    .rotationEffect(.degrees(Double(depth) * -7))
                    .offset(x: CGFloat(depth) * -2, y: CGFloat(depth) * 1.5)
                    .opacity(1 - Double(depth) * 0.25)
                    .zIndex(Double(index))
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .offset(y: -44).combined(with: .scale(scale: 1.6)).combined(with: .opacity),
                        removal: .opacity
                    ))
            }
        }
        .frame(width: 24, height: 20)
    }
}
