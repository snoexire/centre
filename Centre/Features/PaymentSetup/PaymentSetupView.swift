import SwiftUI
import SwiftData
import UIKit
import UserNotifications

// Is Centre recording payments, and what to fix if not: a status card,
// four status tiles, the Shortcut buttons and short fix pages.
struct PaymentSetupView: View {
    @Environment(\.openURL)
    private var openURL

    @State private var permissions = OnboardingPermissions()
    @State private var shortcutLinkError: String?

    // Written by Record Payment in Centre; see ShortcutReceiptStatus.
    @AppStorage(ShortcutReceiptStatus.lastReceivedAtKey)
    private var shortcutLastReceivedAtInterval: Double?

    @Query(sort: \PaymentImportEvent.receivedAt, order: .reverse)
    private var events: [PaymentImportEvent]

    @Query
    private var expenses: [CentreExpense]

    private var lastReceivedAt: Date? {
        shortcutLastReceivedAtInterval.map(Date.init(timeIntervalSince1970:))
    }

    // The newest payment the Shortcut recorded.
    private var lastPayment: CentreExpense? {
        guard let id = events.lazy.compactMap(\.linkedExpenseID).first else { return nil }
        return expenses.first { $0.notificationID == id }
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    statusCard
                        .padding(.bottom, 10)
                    tiles
                    shortcutButtons
                }
                // The tiles fill their Grid row; without this the List
                // sized the row too short and cut off the buttons.
                .fixedSize(horizontal: false, vertical: true)
                .listRowInsets(EdgeInsets())
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Section {
                NavigationLink("Record AlipayHK, PayMe and bank payments") {
                    PaymentFixView.screenPayment
                }
            } footer: {
                Text("Press the Action Button or double-tap the back of your iPhone on the payment\u{2019}s \u{201C}successful\u{201D} screen.")
            }

            Section {
                NavigationLink("A payment didn\u{2019}t show up") {
                    PaymentFixView.missingPayment
                }
                NavigationLink("The place is wrong") {
                    PaymentFixView.wrongPlace
                }
                NavigationLink("A card isn\u{2019}t being recorded") {
                    PaymentSourcesView(returnsToPaymentSetup: true)
                }
            } header: {
                Text("Something not working?")
            } footer: {
                Text("You can add other payments, like a physical Octopus card, with +.")
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(20)
        .modifier(RefreshPermissions(permissions: permissions))
        .navigationTitle("Payment Setup")
        .navigationBarTitleDisplayMode(.large)
        .alert(
            "Couldn\u{2019}t open the Shortcut link",
            isPresented: Binding(
                get: { shortcutLinkError != nil },
                set: { if !$0 { shortcutLinkError = nil } }
            )
        ) {
            Button("Copy link") {
                UIPasteboard.general.string = CentreShortcut.installURLString
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(shortcutLinkError ?? "")
        }
    }

    // MARK: Status

    private var statusCard: some View {
        let recording = lastReceivedAt != nil
        return HStack(spacing: 16) {
            Image(systemName: recording ? "checkmark" : "hourglass")
                .font(.title2.weight(.bold))
                .foregroundStyle(recording ? Color.green : Color.orange)
                .frame(width: 56, height: 56)
                .background((recording ? Color.green : Color.orange).opacity(0.16), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(recording ? "Recording your payments" : "Waiting for your first payment")
                    .font(.title3.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                if let lastReceivedAt {
                    TimelineView(.everyMinute) { context in
                        Text(Self.lastText(at: lastReceivedAt, payment: lastPayment, now: context.date))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 22)
        .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // "Last one 2 min ago · HK$32.50 Octopus"
    static func lastText(at date: Date, payment: CentreExpense?, now: Date = Date()) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        let ago: String
        switch minutes {
        case ..<1: ago = "just now"
        case ..<60: ago = "\(minutes) min ago"
        case ..<(24 * 60): ago = "\(minutes / 60) hr ago"
        default: ago = date.formatted(.relative(presentation: .named, unitsStyle: .wide))
        }
        guard let payment else { return "Last one \(ago)" }
        return "Last one \(ago) · \(hkd(payment.amountInCents)) \(payment.paymentMethod)"
    }

    private var tiles: some View {
        let installed = lastReceivedAt != nil
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                SetupTile(title: "Shortcut", symbol: "square.stack.3d.up.fill",
                          isOn: installed, onText: "Installed",
                          actionTitle: "Install", action: installShortcut)
                SetupTile(title: "Automation", symbol: "gearshape.2.fill",
                          isOn: installed, onText: "Running",
                          actionTitle: "Turn On", action: openShortcuts)
            }
            GridRow {
                SetupTile(title: "Notifications", symbol: "bell.fill",
                          isOn: permissions.notifications == .allowed, onText: "On",
                          actionTitle: "Turn On") {
                    if permissions.notifications == .denied {
                        openSettings(UIApplication.openNotificationSettingsURLString)
                    } else {
                        Task { await permissions.requestNotifications() }
                    }
                }
                SetupTile(title: "Location", symbol: "location.fill",
                          isOn: permissions.location == .allowed, onText: "On",
                          actionTitle: "Turn On") {
                    if permissions.location == .denied {
                        openSettings(UIApplication.openSettingsURLString)
                    } else {
                        permissions.requestLocation()
                    }
                }
            }
        }
    }

    private var shortcutButtons: some View {
        HStack(spacing: 10) {
            if lastReceivedAt != nil {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark")
                    Text("Shortcut installed")
                }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color(.tertiarySystemFill), in: Capsule())
                    .opacity(0.8)
                    .accessibilityAddTraits(.isStaticText)
            } else {
                Button(action: installShortcut) {
                    Text("Install Shortcut")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(.systemBackground))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color.primary, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Button(action: openShortcuts) {
                Text("Open Shortcuts")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color.centreCard, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Actions

    private func installShortcut() {
        Task { await openShortcutInstallLink() }
    }

    private func openShortcuts() {
        if let url = URL(string: "shortcuts://") { openURL(url) }
    }

    private func openSettings(_ string: String) {
        if let url = URL(string: string) { openURL(url) }
    }

    // Uses the system URL handler so iOS routes the iCloud link to Shortcuts.
    private func openShortcutInstallLink() async {
        guard let url = CentreShortcut.installURL else {
            shortcutLinkError = "The Shortcut link in this build is not a valid iCloud Shortcuts link. Contact the beta owner."
            return
        }
        let opened = await UIApplication.shared.open(url)
        if !opened {
            shortcutLinkError = "iOS could not open \(CentreShortcut.installURLString). Copy the link and open it in Safari, or check that the Shortcuts app is installed."
        }
    }
}

// One status tile: a symbol, its name and On, or a red outline and a
// Turn On button when it's off.
private struct SetupTile: View {
    let title: String
    let symbol: String
    let isOn: Bool
    let onText: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(Color(.tertiarySystemFill), in: Circle())
                Spacer()
                Image(systemName: isOn ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(isOn ? Color.green : Color.moneyOwe)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.body.weight(.semibold))
                if isOn {
                    Text(onText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Button(actionTitle, action: action)
                        .buttonStyle(.centreSmall)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.centreCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.moneyOwe, lineWidth: isOn ? 0 : 1.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isOn ? onText : "Off")
    }
}

// A short fix: numbered steps and, where it helps, a way to get help.
struct PaymentFixView: View {
    let title: String
    let steps: [String]
    var showsContact = false
    var note: String?

    var body: some View {
        List {
            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                            .frame(width: 24, height: 24)
                            .background(Color(.tertiarySystemFill), in: Circle())
                        Text(step)
                    }
                    .padding(.vertical, 2)
                }
            } footer: {
                if let note { Text(note) }
            }
            if showsContact {
                Section {
                    CentreContactLink()
                } footer: {
                    Text("Don\u{2019}t include card details when you write.")
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    static let screenPayment = PaymentFixView(
        title: "AlipayHK, PayMe and banks",
        steps: [
            "Open Shortcuts, tap +, and name it \u{201C}Centre Screen Pay\u{201D}.",
            "Add \u{201C}Take Screenshot\u{201D}.",
            "Add \u{201C}Extract Text from Image\u{201D}.",
            "Optional — add “Get Current Location” so Centre can name the shop.",
            "Add “Record Payment from Screen” (Centre). Set Screen Text to Text from Image. If you added the location step, set Location to Current Location.",
            "iPhone 15 Pro or later: Settings \u{2192} Action Button \u{2192} Shortcut \u{2192} Centre Screen Pay.",
            "Or any iPhone: Settings \u{2192} Accessibility \u{2192} Touch \u{2192} Back Tap \u{2192} Double Tap \u{2192} Centre Screen Pay.",
            "After paying, press the Action Button or double-tap the back of your iPhone while the \u{201C}successful\u{201D} screen is showing. Opening the payment from the app\u{2019}s history works too."
        ],
        note: "The screenshot isn\u{2019}t saved to Photos and isn\u{2019}t sent anywhere. Centre saves a location only if the screen shows a payment time within the last two minutes. Running it from Control Center doesn\u{2019}t work, because Control Center covers the screen."
    )

    static let missingPayment = PaymentFixView(
        title: "Missing payment",
        steps: [
            "In Shortcuts, open Automation and check the Centre automation is on and set to Run Immediately.",
            "Check the payment\u{2019}s notification arrived from Wallet.",
            "From a new card? Open Cards to record, tap + and add the card.",
            "Still missing? Add it with + on Spending. Look through Spending first so it isn\u{2019}t added twice."
        ],
        showsContact: true
    )

    static let wrongPlace = PaymentFixView(
        title: "Wrong place",
        steps: [
            "Open the payment in Spending and choose the right place.",
            "Allow Location for Centre and for Shortcuts, so the place is taken when you pay.",
            "Set the Centre automation to Run Immediately. A late run can pick up where you went next."
        ]
    )
}
