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

    var body: some View {
        Text(count == 0 ? "Select payments" : "\(count) · \(hkd(cents))")
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(count == 0 ? Color.secondary : Color(.systemBackground))
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(count == 0 ? Color(.tertiarySystemFill) : Color.primary, in: Capsule())
            .fixedSize()
    }
}
