import SwiftUI

// Pieces of the "Add the shortcut" page of ScreenPaymentFlow.

// The shortcut's app-style icon, a large header card and the
// "how it works" strip: screenshot → read → record.
struct ScreenShortcutHeroCard: View {
    @Environment(\.dynamicTypeSize)
    private var dynamicTypeSize

    @ScaledMetric(relativeTo: .title)
    private var iconSize: CGFloat = 64

    private struct Step: Identifiable {
        let icon: String
        let tint: Color
        let label: String
        var id: String { icon }
    }

    private let steps = [
        Step(icon: "camera.viewfinder", tint: .blue, label: "Takes a screenshot"),
        Step(icon: "text.viewfinder", tint: .purple, label: "Reads the payment"),
        Step(icon: "checkmark.circle.fill", tint: .centreGreen, label: "Records it in Centre")
    ]

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 10) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: iconSize * 0.46, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: iconSize, height: iconSize)
                    .background(Color.centreGreen, in: RoundedRectangle(cornerRadius: iconSize * 0.24, style: .continuous))
                    .accessibilityHidden(true)
                Text("Centre Screen Pay")
                    .font(.headline)
            }

            stepStrip

            Text("Runs only when you double-tap the back or press the Action Button.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .centreCard(padding: 20)
    }

    @ViewBuilder
    private var stepStrip: some View {
        let vertical = dynamicTypeSize.isAccessibilitySize
        let layout = vertical
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 4))
        layout {
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                if index > 0 {
                    Image(systemName: vertical ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.top, vertical ? 0 : 16)
                        .padding(.leading, vertical ? 16 : 0)
                        .accessibilityHidden(true)
                }
                stepView(step, number: index + 1, vertical: vertical)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func stepView(_ step: Step, number: Int, vertical: Bool) -> some View {
        let label = Text(step.label)
            .font(.subheadline.weight(.medium))
        Group {
            if vertical {
                HStack(spacing: 14) {
                    IconBadge(systemName: step.icon, tint: step.tint)
                    label
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 8) {
                    IconBadge(systemName: step.icon, tint: step.tint, size: 48)
                    label
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(number): \(step.label)")
    }
}

// Privacy reassurance for screen payments.
struct ScreenShortcutPrivacyCard: View {
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            IconBadge(systemName: "lock.fill", tint: .centreGreen)
            Text("The screenshot isn\u{2019}t saved to Photos and never leaves your iPhone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .centreCard()
        .accessibilityElement(children: .combine)
    }
}

// A quiet text button that reveals the manual build steps.
struct ScreenShortcutBuildDisclosure: View {
    let steps: [String]

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.smooth) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text("Build it yourself instead")
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "expanded" : "collapsed")
            .accessibilityHint("Shows how to build the shortcut by hand")

            if isExpanded {
                ScreenShortcutBuildSteps(steps: steps)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

#Preview("Shortcut pieces") {
    ScrollView {
        VStack(spacing: 14) {
            ScreenShortcutHeroCard()
            ScreenShortcutPrivacyCard()
            ScreenShortcutBuildDisclosure(steps: ["One", "Two", "Three"])
        }
        .padding(24)
    }
    .background(Color.centreBackground)
}

// The numbered manual build steps. Long steps wrap, so each row gets even
// vertical padding and the number sits on the first line of text.
struct ScreenShortcutBuildSteps: View {
    let steps: [String]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, text in
                if index > 0 { Divider().padding(.leading, 40) }
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    StepNumber(number: index + 1)
                    Text(text)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Step \(index + 1): \(text)")
            }
        }
        .centreCard(padding: 16)
    }
}
