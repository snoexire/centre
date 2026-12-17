import SwiftUI
import UIKit

// The startup flow (onboarding v3 design). It only shows what to do;
// explanations and troubleshooting live in Payment Setup.
struct OnboardingView: View {
    static let completedKey = "centre.onboarding.completed"

    private enum Step: Int, CaseIterable {
        case welcome, legal, permissions, shortcut, automation, otherPayments, aboutYou, done

        // Seven segments: welcome … about you.
        static let segments = 7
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
    @State private var otherPaymentsPage: ScreenPaymentPage = .choose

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
        case .otherPayments:
            ScreenPaymentFlow(page: $otherPaymentsPage, onNotNow: next, onFinish: next)
        case .done: done
        }
    }

    private func next() {
        forward = true
        withAnimation(.smooth) {
            step = Step(rawValue: step.rawValue + 1) ?? .done
            otherPaymentsPage = .choose
        }
    }

    private func back() {
        // Other payments has its own pages; step back through those first.
        if step == .otherPayments, let previous = otherPaymentsPage.previous {
            withAnimation(.smooth) { otherPaymentsPage = previous }
            return
        }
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
                Text("Apple Pay and Octopus in Wallet payments, recorded a few seconds after you pay. AlipayHK, WeChat Pay and bank transfers with a tap on the back of your iPhone.")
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
                OnboardingInfoRow(icon: "iphone", tint: .green, title: "Your payments stay on this iPhone",
                        detail: "No account, no ads, no tracking.")
                Divider().padding(.leading, 58)
                OnboardingInfoRow(icon: "building.2", tint: .purple, title: "New places help everyone",
                        detail: "Shops and vending machines you teach Centre are sent to Centre, never amounts or payments. You can switch this off.")
                Divider().padding(.leading, 58)
                OnboardingInfoRow(icon: "exclamationmark.triangle", tint: .orange, title: "Centre is in beta",
                        detail: "It can miss a payment. Your bank or Octopus app has the exact record.")
                Divider().padding(.leading, 58)
                OnboardingInfoRow(icon: "info.circle", tint: .blue, title: "Not financial advice",
                        detail: "Not made by Apple or Octopus Cards Limited.")
            }
            .centreCard()

            VStack(spacing: 0) {
                OnboardingLinkRow(title: "Privacy Policy") { CentrePrivacyView() }
                Divider().padding(.leading, 16)
                OnboardingLinkRow(title: "Terms of Use") { BetaTermsView() }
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
            OnboardingPermissionCard(
                icon: "bell", tint: .red, title: "Notifications",
                detail: "So you know each payment was saved.",
                status: permissions.notifications,
                allow: { Task { await permissions.requestNotifications() } },
                openSettings: openSettings
            )
            OnboardingPermissionCard(
                icon: "location", tint: .blue, title: "Location",
                detail: "So each payment shows where you were.",
                status: permissions.location,
                allow: permissions.requestLocation,
                openSettings: openSettings
            )
            OnboardingInfoRow(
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
                        .foregroundStyle(Color(.systemBackground))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Color.primary, in: Capsule())
                }
            }
            .frame(maxWidth: .infinity)
            .centreCard(padding: 20)

            OnboardingSteps(steps: ["Tap Open Shortcut below", "Tap Add Shortcut", "Come back to Centre"])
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
                        OnboardingInfoRow(icon: "arrow.down.app", tint: .blue, title: "Get Shortcuts",
                                detail: "Free from Apple in the App Store")
                    }
                    .buttonStyle(.plain)
                    Divider().padding(.leading, 58)
                }
                Button {
                    UIPasteboard.general.string = CentreShortcut.installURLString
                } label: {
                    OnboardingInfoRow(icon: "doc.on.doc", tint: .gray, title: "Copy Link",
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

    // MARK: - 6 Other payments (ScreenPaymentFlow)

    // MARK: - 7 About you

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

    // MARK: - 8 Done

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
