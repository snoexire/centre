import SwiftData
import SwiftUI
import UIKit

// The startup flow (onboarding v2 design). It only shows what to do;
// explanations and troubleshooting live in Payment Setup.
struct OnboardingView: View {
    static let completedKey = "centre.onboarding.completed"

    private enum Step: Int, CaseIterable {
        case welcome, legal, permissions, shortcut, automation, test, done
    }

    @Environment(\.dismiss)
    private var dismiss

    @Environment(\.openURL)
    private var openURL

    @AppStorage(OnboardingView.completedKey)
    private var completed = false

    @AppStorage(ShortcutReceiptStatus.lastReceivedAtKey)
    private var lastReceivedAt: Double = 0

    @AppStorage(ShortcutReceiptStatus.lastResultKey)
    private var lastResult = ""

    @Query(sort: \CentreExpense.date, order: .reverse)
    private var expenses: [CentreExpense]

    @State private var step: Step = .welcome
    @State private var permissions = OnboardingPermissions()
    @State private var shortcutFailed = false
    @State private var showingTroubleshooting = false
    @State private var testStartedAt: Double = 0
    @State private var skippedTest = false

    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    if step != .welcome && step != .done {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Back", systemImage: "chevron.left") {
                                step = Step(rawValue: step.rawValue - 1) ?? .welcome
                                shortcutFailed = false
                            }
                        }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
        .sheet(isPresented: $showingTroubleshooting) {
            NavigationStack { troubleshooting }
        }
        .task { await permissions.refresh() }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome: welcome
        case .legal: legal
        case .permissions: permissionsStep
        case .shortcut:
            if shortcutFailed { shortcutFailedStep } else { shortcutStep }
        case .automation: automation
        case .test: test
        case .done: done
        }
    }

    private func next() {
        step = Step(rawValue: step.rawValue + 1) ?? .done
        if step == .test { testStartedAt = Date().timeIntervalSince1970 }
    }

    // MARK: - 1 Welcome

    private var welcome: some View {
        OnboardingPage(
            buttonTitle: "Get Started",
            action: next
        ) {
            VStack(spacing: 20) {
                Image(systemName: "creditcard.and.123")
                    .font(.system(size: 56))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text("Your Wallet payments, recorded.")
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                Text("Centre records Apple Pay and Octopus in Wallet payments a few seconds after you pay, with where you were.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 80)
        }
    }

    // MARK: - 2 Before you start

    private var legal: some View {
        OnboardingPage(
            title: "Before you start",
            buttonTitle: "Agree and Continue",
            action: next
        ) {
            OnboardingRow(
                icon: "iphone",
                title: "Your payments stay on this iPhone",
                detail: "No account, no ads, no tracking."
            )
            OnboardingRow(
                icon: "exclamationmark.triangle",
                title: "Centre is in beta",
                detail: "It can miss or misread a payment. Your bank or Octopus app has the exact record."
            )
            OnboardingRow(
                icon: "info.circle",
                title: "Not financial advice",
                detail: "Centre is an independent app. It isn't made by Apple or Octopus Cards Limited."
            )
            VStack(alignment: .leading, spacing: 12) {
                NavigationLink("Privacy Policy") { CentrePrivacyView() }
                NavigationLink("Terms of Use") { BetaTermsView() }
            }
            Text("By continuing, you agree to the Terms of Use and Privacy Policy. Read them any time in the Control panel under About.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 3 Allow Centre

    private var permissionsStep: some View {
        OnboardingPage(
            title: "Allow Centre",
            subtitle: "Two quick permissions.",
            buttonTitle: "Continue",
            action: next
        ) {
            PermissionCard(
                icon: "bell.badge",
                title: "Notifications",
                why: "So Centre can tell you each payment was saved.",
                ifNo: "Payments are still saved, just without a confirmation.",
                status: permissions.notifications,
                allow: { Task { await permissions.requestNotifications() } },
                openSettings: openSettings
            )
            PermissionCard(
                icon: "location",
                title: "Location",
                why: "So each payment shows where you were, like \u{201C}Morningside Canteen\u{201D}.",
                ifNo: "Payments are saved without a place. You can add one by hand.",
                status: permissions.location,
                allow: permissions.requestLocation,
                openSettings: openSettings
            )
            OnboardingNote(
                title: "Shortcuts may ask once",
                text: "The first time you pay, Shortcuts may ask to use your location. Tap Allow so the place gets saved. Missed it? Settings › Privacy & Security › Location Services › Shortcuts › While Using the App."
            )
        }
    }

    // MARK: - 4 Add the shortcut

    private var shortcutStep: some View {
        OnboardingPage(
            stepLabel: "Step 1 of 3",
            title: "Add the Centre shortcut",
            subtitle: "This opens Apple's Shortcuts app, ready to add it.",
            buttonTitle: "Open Shortcut",
            action: openShortcut,
            secondaryTitle: "I've added it",
            secondaryAction: next
        ) {
            NumberedSteps(steps: [
                "Tap Open Shortcut below.",
                "In Shortcuts, tap Add Shortcut.",
                "Come back to Centre."
            ])
            Button("Link didn't open?") { shortcutFailed = true }
                .font(.subheadline)
        }
    }

    private var shortcutFailedStep: some View {
        OnboardingPage(
            stepLabel: "Step 1 of 3",
            title: "Shortcuts didn't open",
            subtitle: "The Shortcuts app may have been removed, or Screen Time may be blocking it.",
            buttonTitle: "Try Again",
            action: openShortcut,
            secondaryTitle: "I've added it",
            secondaryAction: next
        ) {
            if let appStore = URL(string: "https://apps.apple.com/app/id915249334") {
                Link(destination: appStore) {
                    OnboardingRow(icon: "arrow.down.app", title: "Get Shortcuts", detail: "Free from Apple in the App Store")
                }
                .buttonStyle(.plain)
            }
            Button {
                UIPasteboard.general.string = CentreShortcut.installURLString
            } label: {
                OnboardingRow(icon: "doc.on.doc", title: "Copy Link", detail: "Paste it into Safari to open the shortcut")
            }
            .buttonStyle(.plain)
            Text("Using a school or work iPhone? Your admin may need to allow Shortcuts.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func openShortcut() {
        guard let url = CentreShortcut.installURL else {
            shortcutFailed = true
            return
        }
        openURL(url) { opened in
            shortcutFailed = !opened
        }
    }

    // MARK: - 5 Turn on the automation

    private var automation: some View {
        OnboardingPage(
            stepLabel: "Step 2 of 3",
            title: "Turn on the automation",
            subtitle: "iOS switches new automations off when you add them. Open Shortcuts, tap Automation at the bottom, then:",
            buttonTitle: "Open Shortcuts",
            action: { if let url = URL(string: "shortcuts://") { openURL(url) } },
            secondaryTitle: "I've done all three",
            secondaryAction: next
        ) {
            NumberedSteps(steps: [
                "Find Record Payment in Centre and switch it on.",
                "Choose Run Immediately. Otherwise iOS asks you every time you pay.",
                // Exact wording to be confirmed after device testing.
                "Leave its notification setting switched on."
            ])
        }
    }

    // MARK: - 6 Test payment

    private var paymentArrived: Bool {
        testStartedAt > 0 && lastReceivedAt >= testStartedAt
    }

    private var test: some View {
        OnboardingPage(
            stepLabel: "Step 3 of 3",
            title: "Make a small payment",
            subtitle: "Pay for anything with Apple Pay or Octopus in Wallet. A drink or a bus ride is fine.",
            buttonTitle: paymentArrived ? "Continue" : "Skip for now",
            action: {
                skippedTest = !paymentArrived
                next()
            },
            secondaryTitle: paymentArrived ? nil : "It's not working",
            secondaryAction: { showingTroubleshooting = true }
        ) {
            if paymentArrived {
                TestResult(expense: expenses.first, result: lastResult)
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Waiting for your first payment…")
                            .font(.headline)
                        Text("You can switch apps. Centre will notify you when it arrives.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }

    private var troubleshooting: some View {
        List {
            Section {
                Text("Usually the automation is still off. iOS switches it off when you add it.")
            }
            Section("In Shortcuts › Automation") {
                Label("Record Payment in Centre is switched on", systemImage: "1.circle")
                Label("Run Immediately is chosen", systemImage: "2.circle")
                Label("Its notification setting is on", systemImage: "3.circle")
                Button("Open Shortcuts") {
                    if let url = URL(string: "shortcuts://") { openURL(url) }
                }
            }
            Section("Also check") {
                Text("You paid with Wallet: Apple Pay or Octopus in Wallet. A physical Octopus card or Alipay won't trigger it.")
                Text("Can't find the automation? Go back and add the shortcut again.")
                if CaptureLogFeature.isEnabled {
                    NavigationLink("Open Capture Log") { CaptureLogView() }
                }
            }
        }
        .navigationTitle("Not working yet?")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { showingTroubleshooting = false }
            }
        }
    }

    // MARK: - 7 Done

    private var done: some View {
        OnboardingPage(
            buttonTitle: "Start Using Centre",
            action: {
                completed = true
                dismiss()
            }
        ) {
            VStack(spacing: 16) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text(skippedTest ? "Almost there" : "You're all set")
                    .font(.largeTitle.bold())
                Text(skippedTest
                     ? "Make a Wallet payment any time. A Centre notification appears a few seconds after you pay."
                     : "A Centre notification appears a few seconds after each Wallet payment.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Text("Help and how it works: Control panel › Payment Setup.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 80)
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

private struct OnboardingPage<Content: View>: View {
    var stepLabel: String?
    var title: String?
    var subtitle: String?
    let buttonTitle: String
    let action: () -> Void
    var secondaryTitle: String?
    var secondaryAction: () -> Void = {}
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let stepLabel {
                    Text(stepLabel.uppercased())
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tint)
                }
                if let title {
                    Text(title).font(.largeTitle.bold())
                }
                if let subtitle {
                    Text(subtitle).foregroundStyle(.secondary)
                }
                content
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Button(action: action) {
                    Text(buttonTitle).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                if let secondaryTitle {
                    Button(secondaryTitle, action: secondaryAction)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
            .background(.bar)
        }
    }
}

private struct OnboardingRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct OnboardingNote: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: "info.circle").font(.subheadline.weight(.semibold))
            Text(text).font(.footnote).foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct NumberedSteps: View {
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, text in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(.tint))
                        .accessibilityHidden(true)
                    Text(text)
                }
            }
        }
    }
}

private struct PermissionCard: View {
    let icon: String
    let title: String
    let why: String
    let ifNo: String
    let status: OnboardingPermissions.Status
    let allow: () -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            OnboardingRow(icon: icon, title: title, detail: why)
            Text("If you say no: \(ifNo)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            switch status {
            case .notAsked:
                Button("Allow \(title)", action: allow).buttonStyle(.bordered)
            case .allowed:
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.tint)
            case .denied:
                // iOS only asks once; after that it's a switch in Settings.
                Button("Turn On in Settings", action: openSettings).buttonStyle(.bordered)
            }
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct TestResult: View {
    let expense: CentreExpense?
    let result: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let expense {
                Label(
                    "Got it! \(hkd(expense.amountInCents)) · \(ExpensePlaceAnnotation.displayText(in: expense.merchant))",
                    systemImage: "checkmark.circle.fill"
                )
                .font(.headline)
                .foregroundStyle(.tint)
                Text("You're set up. A Centre notification should have appeared too.")
                    .foregroundStyle(.secondary)
                if expense.latitude == nil {
                    Text("No place? Allow location for Centre and for Shortcuts. The payment is still saved.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                // A new card label waits for approval in Cards to record.
                Label("Centre received it", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.tint)
                Text(result).foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
    }
}
