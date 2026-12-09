import SwiftUI
import UIKit

// The startup flow (onboarding v3 design). It only shows what to do;
// explanations and troubleshooting live in Payment Setup.
struct OnboardingView: View {
    static let completedKey = "centre.onboarding.completed"

    private enum Step: Int, CaseIterable {
        case welcome, legal, permissions, shortcut, automation, aboutYou, done

        // Six segments: welcome … automation.
        static let segments = 6
        var progress: Int { min(rawValue + 1, Self.segments) }
    }

    @Environment(\.dismiss)
    private var dismiss

    @Environment(\.openURL)
    private var openURL

    @AppStorage(OnboardingView.completedKey)
    private var completed = false

    @State private var step: Step = .welcome
    @State private var forward = true
    @State private var permissions = OnboardingPermissions()
    @State private var shortcutFailed = false
    @State private var profile = AboutYou.Profile.saved

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                content
                    .id(step)
                    .transition(.push(from: forward ? .trailing : .leading))
            }
            .background(Color.centreBackground)
            .toolbar(.hidden, for: .navigationBar)
        }
        .interactiveDismissDisabled()
        .task { await permissions.refresh() }
    }

    @ViewBuilder
    private var header: some View {
        if step != .done {
            HStack(spacing: 16) {
                if step != .welcome {
                    CircleBackButton(action: back)
                }
                StepProgressBar(current: step.progress, total: Step.segments)
            }
            .frame(minHeight: 44)
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome: welcome
        case .legal: legal
        case .aboutYou: aboutYou
        case .permissions: permissionsStep
        case .shortcut:
            if shortcutFailed { shortcutFailedStep } else { shortcutStep }
        case .automation: automation
        case .done: done
        }
    }

    private func next() {
        forward = true
        withAnimation(.smooth) {
            step = Step(rawValue: step.rawValue + 1) ?? .done
        }
    }

    private func back() {
        forward = false
        withAnimation(.smooth) {
            step = Step(rawValue: step.rawValue - 1) ?? .welcome
            shortcutFailed = false
        }
    }

    // MARK: - 1 Welcome

    private var welcome: some View {
        VStack(spacing: 0) {
            WelcomeIllustration()
                .frame(maxHeight: .infinity)
            VStack(spacing: 12) {
                Text("Every tap,\nwritten down.")
                    .font(.system(size: 34, weight: .bold))
                Text("Apple Pay and Octopus in Wallet payments, recorded a few seconds after you pay.")
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            OnboardingFooter(title: "Get Started", action: next)
        }
    }

    // MARK: - 2 Before you start

    private var legal: some View {
        OnboardingPage(title: "Before you start") {
            VStack(spacing: 0) {
                InfoRow(icon: "iphone", tint: .green, title: "Your payments stay on this iPhone",
                        detail: "No account, no ads, no tracking.")
                Divider().padding(.leading, 58)
                InfoRow(icon: "building.2", tint: .purple, title: "New places help everyone",
                        detail: "Shops and vending machines you teach Centre are sent to Centre, never amounts or payments. You can switch this off.")
                Divider().padding(.leading, 58)
                InfoRow(icon: "exclamationmark.triangle", tint: .orange, title: "Centre is in beta",
                        detail: "It can miss a payment. Your bank or Octopus app has the exact record.")
                Divider().padding(.leading, 58)
                InfoRow(icon: "info.circle", tint: .blue, title: "Not financial advice",
                        detail: "Not made by Apple or Octopus Cards Limited.")
            }
            .centreCard()

            VStack(spacing: 0) {
                LinkRow(title: "Privacy Policy") { CentrePrivacyView() }
                Divider().padding(.leading, 16)
                LinkRow(title: "Terms of Use") { BetaTermsView() }
            }
            .centreCard(padding: 0)
        } footer: {
            OnboardingFooter(
                note: "By continuing, you agree to the Terms of Use and Privacy Policy.",
                title: "Agree and Continue",
                action: next
            )
        }
    }

    // MARK: - 3 Permissions

    private var permissionsStep: some View {
        OnboardingPage(
            title: "Two quick permissions",
            subtitle: "Both are optional. Centre still records payments without them."
        ) {
            PermissionCard(
                icon: "bell", tint: .red, title: "Notifications",
                detail: "So you know each payment was saved.",
                status: permissions.notifications,
                allow: { Task { await permissions.requestNotifications() } },
                openSettings: openSettings
            )
            PermissionCard(
                icon: "location", tint: .blue, title: "Location",
                detail: "So each payment shows where you were.",
                status: permissions.location,
                allow: permissions.requestLocation,
                openSettings: openSettings
            )
            InfoRow(
                icon: "square.stack.3d.up", tint: .purple, title: "Shortcuts may ask once",
                detail: "The first time you pay, tap Allow so the place is saved. Missed it? Settings › Privacy & Security › Location Services › Shortcuts."
            )
            .centreCard()
        } footer: {
            OnboardingFooter(
                note: "Centre needs both to work properly. Without them: no confirmation when you pay, and no place on each payment.",
                title: "Next", symbol: "chevron.right", action: next
            )
        }
    }

    // MARK: - 4 Add the shortcut

    private var shortcutStep: some View {
        OnboardingPage(
            title: "Add the shortcut",
            subtitle: "It passes each Wallet payment to Centre."
        ) {
            VStack(spacing: 14) {
                CentreMark(size: 60)
                Text("Record Payment in Centre").font(.headline)
                Button(action: openShortcut) {
                    Text("Add Shortcut")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Color.blue, in: Capsule())
                }
            }
            .frame(maxWidth: .infinity)
            .centreCard(padding: 20)

            NumberedSteps(steps: ["Tap Open Shortcut below", "Tap Add Shortcut", "Come back to Centre"])
        } footer: {
            OnboardingFooter(
                secondaryTitle: "I've added it", secondaryAction: next,
                title: "Open Shortcut", symbol: "arrow.up.right", action: openShortcut,
                linkTitle: "Link didn't open?", linkAction: { withAnimation { shortcutFailed = true } }
            )
        }
    }

    private var shortcutFailedStep: some View {
        OnboardingPage(
            title: "Shortcuts didn't open",
            subtitle: "The Shortcuts app may have been removed, or Screen Time may be blocking it."
        ) {
            VStack(spacing: 0) {
                if let appStore = URL(string: "https://apps.apple.com/app/id915249334") {
                    Link(destination: appStore) {
                        InfoRow(icon: "arrow.down.app", tint: .blue, title: "Get Shortcuts",
                                detail: "Free from Apple in the App Store")
                    }
                    .buttonStyle(.plain)
                    Divider().padding(.leading, 58)
                }
                Button {
                    UIPasteboard.general.string = CentreShortcut.installURLString
                } label: {
                    InfoRow(icon: "doc.on.doc", tint: .gray, title: "Copy Link",
                            detail: "Paste it into Safari to open the shortcut")
                }
                .buttonStyle(.plain)
            }
            .centreCard()
            Text("Using a school or work iPhone? Your admin may need to allow Shortcuts.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } footer: {
            OnboardingFooter(
                secondaryTitle: "I've added it", secondaryAction: next,
                title: "Try Again", action: openShortcut
            )
        }
    }

    private func openShortcut() {
        guard let url = CentreShortcut.installURL else {
            shortcutFailed = true
            return
        }
        openURL(url) { opened in
            withAnimation { shortcutFailed = !opened }
        }
    }

    // MARK: - 5 Turn on the automation

    private var automation: some View {
        OnboardingPage(
            title: "Turn on the automation",
            subtitle: "Open Shortcuts, tap Automation at the bottom, then do this:"
        ) {
            AutomationDemo()
        } footer: {
            OnboardingFooter(
                secondaryTitle: "I've turned it on", secondaryAction: next,
                title: "Open Shortcuts", symbol: "arrow.up.right",
                action: { if let url = URL(string: "shortcuts://") { openURL(url) } }
            )
        }
    }

    // MARK: - 6 About you

    private var aboutYou: some View {
        OnboardingPage(
            title: "About you",
            subtitle: AboutYou.subtitle
        ) {
            AboutYouFields(profile: $profile)
        } footer: {
            OnboardingFooter(title: "Next", symbol: "chevron.right") {
                profile.save()
                next()
            }
            .disabled(!profile.isComplete)
        }
    }

    // MARK: - 7 Done

    private var done: some View {
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                DoneMark()
                Text("You're all set")
                    .font(.system(size: 34, weight: .bold))
                Text("Next time you pay with Apple Pay or Octopus in Wallet, a Centre notification appears a few seconds later.")
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .frame(maxHeight: .infinity)

            OnboardingFooter(
                note: "Help any time in Control panel › Payment Setup",
                title: "Start Using Centre",
                action: {
                    completed = true
                    dismiss()
                }
            )
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    // Existing testers already set up Centre, so they skip the flow.
    static func isExistingUser(hasExpenses: Bool, hasCards: Bool) -> Bool {
        hasExpenses || hasCards || ShortcutReceiptStatus.lastReceivedAt() != nil
    }
}

// MARK: - Building blocks

struct OnboardingPage<Content: View, Footer: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title).font(.system(size: 34, weight: .bold))
                    if let subtitle {
                        Text(subtitle).foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 6)
                content
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.immediately)
        .safeAreaInset(edge: .bottom) { footer }
    }
}

// Note, then either one full-width button or "secondary · Primary",
// then an optional small link.
struct OnboardingFooter: View {
    var note: String?
    var secondaryTitle: String?
    var secondaryAction: () -> Void = {}
    let title: String
    var symbol: String?
    let action: () -> Void
    var linkTitle: String?
    var linkAction: () -> Void = {}

    var body: some View {
        VStack(spacing: 14) {
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 16) {
                if let secondaryTitle {
                    Button(secondaryTitle, action: secondaryAction)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 8)
                }
                Button(action: action) {
                    HStack(spacing: 6) {
                        Text(title)
                        if let symbol {
                            Image(systemName: symbol).font(.subheadline.weight(.bold))
                        }
                    }
                }
                .buttonStyle(.centrePrimary)
            }
            if let linkTitle {
                Button(linkTitle, action: linkAction)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Color.centreBackground)
    }
}

private struct InfoRow: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            IconBadge(systemName: icon, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

private struct LinkRow<Destination: View>: View {
    let title: String
    @ViewBuilder let destination: Destination

    var body: some View {
        NavigationLink {
            destination
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct NumberedSteps: View {
    let steps: [String]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, text in
                if index > 0 { Divider().padding(.leading, 40) }
                HStack(spacing: 14) {
                    StepNumber(number: index + 1)
                    Text(text)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 48)
            }
        }
        .centreCard(padding: 16)
    }
}

private struct PermissionCard: View {
    let icon: String
    let tint: Color
    let title: String
    let detail: String
    let status: OnboardingPermissions.Status
    let allow: () -> Void
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            IconBadge(systemName: icon, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            switch status {
            case .notAsked:
                Button("Allow", action: allow).buttonStyle(.centreSmall)
            case .allowed:
                Label("Allowed", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
            case .denied:
                // iOS only asks once; after that it's a switch in Settings.
                Button("Settings", action: openSettings).buttonStyle(.centreSmall)
            }
        }
        .centreCard()
        .shadow(color: .black.opacity(status == .notAsked ? 0.06 : 0), radius: 12, y: 4)
    }
}

// MARK: - Animations

// Payments arrive one after another: the notification updates, the
// budget counts down and the ring moves. Loops while on screen.
private struct WelcomeIllustration: View {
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
private struct DoneMark: View {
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
private struct AutomationDemo: View {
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
