import SwiftUI
import SwiftData
import UIKit

// The pages of the screen-payment setup: pick apps, build the Shortcut,
// bind it to Back Tap or the Action Button, then try it.
enum ScreenPaymentPage: Int, CaseIterable {
    case choose, shortcut, trigger, test

    var previous: ScreenPaymentPage? { Self(rawValue: rawValue - 1) }
    var next: ScreenPaymentPage? { Self(rawValue: rawValue + 1) }
}

// Payment Setup's pushed screen. Onboarding shows ScreenPaymentFlow
// directly, under its own header.
struct ScreenPaymentSetupView: View {
    @Environment(\.dismiss)
    private var dismiss

    @State private var page: ScreenPaymentPage = .choose

    var body: some View {
        VStack(spacing: 0) {
            StepProgressBar(current: page.rawValue + 1, total: ScreenPaymentPage.allCases.count)
                .padding(.horizontal, 24)
                .padding(.top, 4)
            ScreenPaymentFlow(page: $page, onNotNow: { dismiss() }, onFinish: { dismiss() })
        }
        .background(Color.centreBackground)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(page != .choose)
        .toolbar {
            if let previous = page.previous {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        withAnimation(.smooth) { page = previous }
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                    }
                }
            }
        }
    }
}

struct ScreenPaymentFlow: View {
    @Binding var page: ScreenPaymentPage
    var onNotNow: () -> Void
    var onFinish: () -> Void
    // The one-tap iCloud install link. Nil means the user builds it by hand.
    var screenInstallURL: URL? = CentreShortcut.screenInstallURL

    @Environment(\.openURL)
    private var openURL

    @Environment(\.modelContext)
    private var modelContext

    @State private var selection = ScreenPaymentSetup.apps()
    @State private var recorded: ScreenPaymentRecorded?

    var body: some View {
        content
            .id(page)
            .transition(.opacity)
            .task(id: page) { await watchForPayment() }
    }

    @ViewBuilder
    private var content: some View {
        switch page {
        case .choose: choose
        case .shortcut: shortcut
        case .trigger: trigger
        case .test: test
        }
    }

    private func go(to page: ScreenPaymentPage?) {
        guard let page else { return }
        withAnimation(.smooth) { self.page = page }
    }

    private func finish() {
        ScreenPaymentSetup.save(selection)
        onFinish()
    }

    // MARK: a. Choose

    private var choose: some View {
        OnboardingPage(
            title: "Other ways you pay",
            subtitle: "Centre records Apple Pay and Octopus on its own. For these, one more shortcut lets you record a payment by tapping the back of your iPhone."
        ) {
            VStack(spacing: 0) {
                ForEach(Array(ScreenPaymentApp.allCases.enumerated()), id: \.element) { index, app in
                    if index > 0 { Divider().padding(.leading, 58) }
                    ScreenPaymentAppRow(app: app, isSelected: selection.contains(app)) {
                        if selection.contains(app) {
                            selection.remove(app)
                        } else {
                            selection.insert(app)
                        }
                    }
                }
            }
            .centreCard(padding: 12)
        } footer: {
            OnboardingFooter(
                secondaryTitle: "Not now", secondaryAction: onNotNow,
                title: "Set up", action: { go(to: .shortcut) },
                isEnabled: ScreenPaymentSetup.canSetUp(selection)
            )
        }
    }

    // MARK: b. Add the shortcut

    private static let buildSteps = [
        "Open Shortcuts, tap +, and name it \u{201C}Centre Screen Pay\u{201D}.",
        "Add \u{201C}Take Screenshot\u{201D}.",
        "Add \u{201C}Extract Text from Image\u{201D}.",
        "Optional: add \u{201C}Get Current Location\u{201D} so Centre can name the shop.",
        "Add \u{201C}Record Payment from Screen\u{201D} (Centre). Set Screen Text to Text from Image. If you added the location step, set Location to Current Location."
    ]

    @ViewBuilder
    private var shortcut: some View {
        if let screenInstallURL {
            OnboardingPage(
                title: "Add the shortcut",
                subtitle: "One tap adds it to Shortcuts."
            ) {
                ScreenShortcutHeroCard()
                ScreenShortcutPrivacyCard()
                ScreenShortcutBuildDisclosure(steps: Self.buildSteps)
                    .padding(.top, 2)
            } footer: {
                OnboardingFooter(
                    secondaryTitle: "I\u{2019}ve added it", secondaryAction: { go(to: .trigger) },
                    title: "Add shortcut", symbol: "arrow.up.right",
                    action: { openURL(screenInstallURL) }
                )
            }
        } else {
            OnboardingPage(
                title: "Add the shortcut",
                subtitle: "Build it once in Shortcuts. It takes a screenshot, reads the text and passes the payment to Centre."
            ) {
                ScreenShortcutBuildSteps(steps: Self.buildSteps)
                ScreenShortcutPrivacyCard()
            } footer: {
                OnboardingFooter(
                    secondaryTitle: "I\u{2019}ve added it", secondaryAction: { go(to: .trigger) },
                    title: "Open Shortcuts", symbol: "arrow.up.right",
                    action: { if let url = URL(string: "shortcuts://") { openURL(url) } }
                )
            }
        }
    }

    // MARK: c. Choose how to run it

    private var trigger: some View {
        OnboardingPage(
            title: "Choose how to run it",
            subtitle: "Pick one. Either runs the shortcut on whatever is on screen."
        ) {
            OnboardingInfoRow(
                icon: "hand.tap.fill", tint: .blue, title: "Back Tap",
                detail: "Any iPhone. Settings \u{2192} Accessibility \u{2192} Touch \u{2192} Back Tap \u{2192} Double Tap \u{2192} Centre Screen Pay."
            )
            .centreCard()
            OnboardingInfoRow(
                icon: "button.horizontal.top.press.fill", tint: .orange, title: "Action Button",
                detail: "iPhone 15 Pro or later. Settings \u{2192} Action Button \u{2192} Shortcut \u{2192} Centre Screen Pay."
            )
            .centreCard()
            Text("Running it from Control Center doesn\u{2019}t work, because Control Center covers the screen.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } footer: {
            OnboardingFooter(
                secondaryTitle: "I\u{2019}ve set it up", secondaryAction: { go(to: .test) },
                title: "Open Settings", symbol: "arrow.up.right",
                action: { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            )
        }
    }

    // MARK: d. Try it

    private var test: some View {
        OnboardingPage(
            title: "Try it",
            subtitle: "Pay with one of them, or open a past payment in its history, then:"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(ScreenPaymentApp.allCases.filter(selection.contains)) { app in
                    HStack(alignment: .top, spacing: 14) {
                        IconBadge(systemName: app.symbol, tint: app.tint, size: 36)
                        Text("**\(app.name):** double-tap the back of your iPhone \(app.hint)")
                        Spacer(minLength: 0)
                    }
                }
                Text("Or press the Action Button, if you chose it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .centreCard()
            ScreenPaymentTryStatus(recorded: recorded)
        } footer: {
            OnboardingFooter(
                secondaryTitle: "Skip test", secondaryAction: finish,
                title: "Done", action: finish
            )
        }
    }

    // While Try it is open, look for a screen payment recorded after it
    // opened. The Shortcut saves in its own context (maybe its own
    // process), so read the store afresh every couple of seconds.
    private func watchForPayment() async {
        guard page == .test else { return }
        let openedAt = Date.now
        recorded = nil
        let container = modelContext.container
        while !Task.isCancelled {
            let found = ScreenPaymentRecorded.latest(since: openedAt, in: ModelContext(container))
            if let found, found != recorded {
                recorded = found
                AccessibilityNotification.Announcement(found.text).post()
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }
}

// MARK: - Pieces

extension ScreenPaymentApp {
    var tint: Color {
        switch self {
        case .alipayHK: .blue
        case .wechatPay: .green
        case .payMe: .red
        case .bank: .indigo
        }
    }
}

private struct ScreenPaymentAppRow: View {
    let app: ScreenPaymentApp
    let isSelected: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 14) {
                IconBadge(systemName: app.symbol, tint: app.tint)
                Text(app.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.centreGreen : Color(.tertiaryLabel))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 6)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(app.name)
        .accessibilityValue(isSelected ? "selected" : "not selected")
        .sensoryFeedback(.selection, trigger: isSelected)
    }
}

// The newest payment recorded from a screen.
struct ScreenPaymentRecorded: Equatable {
    let id: String
    let merchant: String
    let amountInCents: Int

    var text: String { "Recorded \(merchant) \(hkd(amountInCents))" }

    // Screen payments are saved with a "back-tap" import event that links
    // to the expense (PaymentImportService+Screen).
    static func latest(since date: Date, in context: ModelContext) -> ScreenPaymentRecorded? {
        let source = "back-tap"
        let status = "recorded"
        var request = FetchDescriptor<PaymentImportEvent>(
            predicate: #Predicate { $0.source == source && $0.status == status && $0.receivedAt >= date },
            sortBy: [SortDescriptor(\.receivedAt, order: .reverse)]
        )
        request.fetchLimit = 1
        guard let event = try? context.fetch(request).first,
              let id = event.linkedExpenseID else { return nil }
        var expenseRequest = FetchDescriptor<CentreExpense>(
            predicate: #Predicate { $0.notificationID == id }
        )
        expenseRequest.fetchLimit = 1
        guard let expense = try? context.fetch(expenseRequest).first else { return nil }
        return ScreenPaymentRecorded(
            id: id,
            merchant: ExpensePlaceAnnotation.merchant(in: expense.merchant),
            amountInCents: expense.amountInCents
        )
    }
}

private struct ScreenPaymentTryStatus: View {
    let recorded: ScreenPaymentRecorded?

    var body: some View {
        HStack(spacing: 14) {
            if let recorded {
                Image(systemName: "checkmark")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Color.green)
                    .frame(width: 44, height: 44)
                    .background(Color.green.opacity(0.16), in: Circle())
                    .accessibilityHidden(true)
                Text(recorded.text)
                    .font(.headline)
            } else {
                ProgressView()
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Waiting for a payment\u{2026}")
                        .font(.headline)
                    Text("Come back to Centre after you double-tap.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .centreCard()
        .accessibilityElement(children: .combine)
        .animation(.smooth, value: recorded)
    }
}

// MARK: - Previews

private let previewContainer: ModelContainer? = try? ModelContainer(
    for: CentreExpense.self, PaymentImportEvent.self,
    configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
)

private struct FlowPreview: View {
    @State var page: ScreenPaymentPage
    var screenInstallURL: URL? = CentreShortcut.screenInstallURL

    var body: some View {
        if let previewContainer {
            ScreenPaymentFlow(page: $page, onNotNow: {}, onFinish: {}, screenInstallURL: screenInstallURL)
                .background(Color.centreBackground)
                .modelContainer(previewContainer)
        }
    }
}

#Preview("Choose") { FlowPreview(page: .choose) }
#Preview("Add the shortcut") { FlowPreview(page: .shortcut, screenInstallURL: nil) }
#Preview("Add the shortcut, one tap") {
    FlowPreview(page: .shortcut, screenInstallURL: previewInstallURL)
}
#Preview("Add the shortcut, one tap, dark XXL") {
    FlowPreview(page: .shortcut, screenInstallURL: previewInstallURL)
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility2)
}

private let previewInstallURL = URL(string: "https://www.icloud.com/shortcuts/0123456789abcdef0123456789abcdef")
#Preview("How to run it") { FlowPreview(page: .trigger) }
#Preview("Try it") { FlowPreview(page: .test) }

#Preview("Try it, recorded") {
    ScreenPaymentTryStatus(recorded: ScreenPaymentRecorded(id: "1", merchant: "Ming Court", amountInCents: 4_250))
        .padding()
        .background(Color.centreBackground)
}

#Preview("Pushed") {
    if let previewContainer {
        NavigationStack { ScreenPaymentSetupView() }
            .modelContainer(previewContainer)
    }
}
