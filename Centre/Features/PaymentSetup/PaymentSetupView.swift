import SwiftUI
import UIKit
import UserNotifications

enum PaymentNotificationPermissionState: Equatable {
    case checking
    case notDetermined
    case enabled
    case denied
    case restricted

    init(status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined:
            self = .notDetermined
        case .authorized, .provisional:
            self = .enabled
        case .denied:
            self = .denied
        case .ephemeral:
            self = .restricted
        @unknown default:
            self = .restricted
        }
    }

    var canRequest: Bool {
        self == .notDetermined
    }

    var shouldOpenSettings: Bool {
        self == .denied || self == .restricted
    }
}

struct PaymentSetupView: View {
    @Environment(\.dismiss)
    private var dismiss

    @State private var permissions = OnboardingPermissions()

    @State private var notificationPermission =
        PaymentNotificationPermissionState.checking
    @State private var permissionError: String?
    @State private var shortcutLinkError: String?

    // Written by Record Payment in Centre; see ShortcutReceiptStatus.
    @AppStorage(ShortcutReceiptStatus.lastReceivedAtKey)
    private var shortcutLastReceivedAtInterval: Double?
    @AppStorage(ShortcutReceiptStatus.lastResultKey)
    private var shortcutLastResult = ""

    private var shortcutLastReceivedAt: Date? {
        shortcutLastReceivedAtInterval.map(Date.init(timeIntervalSince1970:))
    }

    var body: some View {
        Form {
            PermissionWarnings(permissions: permissions)

            Section("Shortcut") {
                Text(
                    "Centre provides one payment action, Record Payment in Centre. "
                    + "It receives a notification title, subtitle, body, and date; "
                    + "location is optional. Centre does not monitor Wallet notifications by itself."
                )

                Button {
                    Task { await openShortcutInstallLink() }
                } label: {
                    Label("Install Centre Shortcut", systemImage: "square.and.arrow.down")
                }

                Text("Installing the Shortcut is only the first step. Shortcut automations are added switched off, so automatic recording does not start until you complete the steps below.")
                    .foregroundStyle(.secondary)

                Text(
                    "The contents of this Shortcut have not been verified for this build. "
                    + "Check the setup status below after your next payment. "
                    + "Do not forward unrelated notifications."
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }

            Section {
                if let lastReceivedAt = shortcutLastReceivedAt {
                    Label {
                        Text("Last payment input received \(lastReceivedAt.formatted(date: .abbreviated, time: .shortened))")
                    } icon: {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                    if !shortcutLastResult.isEmpty {
                        Text("Centre’s result: \(shortcutLastResult)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Label {
                        Text("No payments received yet")
                    } icon: {
                        Image(systemName: "clock")
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Setup status")
            } footer: {
                Text("Updates when a Shortcut runs Record Payment in Centre on this device. It does not confirm which Shortcut ran or that every payment will be captured. Check each payment against your own records.")
            }

            Section("Supported input") {
                Text("Card payments: the notification title is the card label, the subtitle is the recipient, and the entire body is a positive HK$ amount with two decimal places, for example HK$12.50. Other currencies and notification layouts are not supported. This is format support, not a verified list of banks.")
                Text("Octopus: English notifications titled Octopus with a subtitle such as HK$12.50 Purchase or HK$12.50 for Train. Trip in Progress is ignored because it is not a charge.")
                Text("Physical Octopus can always be entered manually using Add expense. Manual entry does not require a Shortcut, card approval or notification permission.")
            }

            Section("Setup order") {
                Text("1. Tap Install Centre Shortcut above. The Shortcuts app opens.")
                Text("2. Review the Shortcut, then tap Add Shortcut. It should show the Record Payment in Centre action. If it shows Unknown Action, stop and contact the beta owner.")
                Text("3. Open Shortcuts → Automation and find the Centre payment automation. It is switched off when added.")
                Text("4. Turn the automation ON and set it to Run Immediately. Otherwise it will ask before each run, or not run at all.")
                Text("5. After your next real payment, check Setup status above and Transactions, or Cards to record → + for a new card awaiting review. Do not make an extra purchase just to test setup.")
            }

            Section("New cards") {
                Text(
                    "The first supported payment from a new card waits for your review. "
                    + "Review its amount, recipient and date, then choose Add card & record "
                    + "to record that exact payment and enable future recording. Not now "
                    + "closes the review without changing the card or recording the payment. "
                    + "If the waiting payment changes, review it and confirm again."
                )

                Text(
                    "Review cards in Control Panel → Cards to record. If you dismiss "
                    + "a discovery alert, tap + there to find detected cards. "
                    + "Enabling an existing card toggle does not approve a waiting payment. "
                    + "Add card without a waiting payment, including a restored card, "
                    + "enables future recording only."
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }

            Section("Notifications") {
                Text(notificationPermissionDescription)

                if notificationPermission.canRequest {
                    Button("Enable notifications") {
                        Task { await requestNotifications() }
                    }
                } else if notificationPermission.shouldOpenSettings {
                    Button("Open notification settings") {
                        Task { await openNotificationSettings() }
                    }
                } else if notificationPermission == .checking {
                    ProgressView("Checking notification access…")
                }
            }

            Section("Location supplied by the Shortcut") {
                Text("If the Shortcut passes Current Location, it is taken when the Shortcut runs. If an automation runs late, that location may differ from where you paid. Check location suggestions before using them.")
                Text(
                    "Location is optional input to the Shortcut. Centre uses a "
                    + "location it receives for nearby place suggestions, can request an Apple MapKit address hint in unresolved off-campus Octopus details, and "
                    + "can store coordinates with the payment. "
                    + "Without location, or when no place matches, the payment "
                    + "can still be recorded and Centre won’t choose a campus venue."
                )

                Text(
                    "You can review or correct place details later from the "
                    + "transaction screen. If Shortcuts requests location access, "
                    + "that permission is handled by iOS when the Shortcut uses location."
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
            }

            Section("Feedback and setup help") {
                Text("Contact the beta owner for setup help or to report an issue. Do not include card details in your report.")
                CentreContactLink()
            }

            Section("If a payment is missing") {
                Text("Centre’s notification permission controls its own alerts, not incoming Wallet capture. If an alert is missing, check Cards to record → +; the discovery alert is attempted only once per card label.")
                Text("If no transaction or detected card appears, check that the original payment notification exists, matches a supported format and reached the Shortcut. A disabled or deleted card will not record future payments. Centre cannot recover a notification that was never passed to it.")
                Text("Unsupported formats are not added to spending and have no review screen in this build. Check your records before entering a missing payment manually to avoid duplicates. Do not change the notification date or text to force a retry.")
                Text("Denied or unavailable location does not prevent recording. Typed Place and CUHK browsing remain available without location permission.")
            }

        }
        .modifier(RefreshPermissions(permissions: permissions))
        .navigationTitle("Payment setup")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .alert(
            "Couldn’t update notification access",
            isPresented: Binding(
                get: { permissionError != nil },
                set: { if !$0 { permissionError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(permissionError ?? "")
        }
        .alert(
            "Couldn’t open the Shortcut link",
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
        .task {
            await refreshNotificationPermission()
        }
    }

    private var notificationPermissionDescription: String {
        switch notificationPermission {
        case .checking:
            "Checking whether Centre can send card discovery alerts."
        case .notDetermined:
            "Allow alerts so Centre can tell you when a new card needs review."
        case .enabled:
            "Notifications are enabled. You can still find detected cards under Cards to record."
        case .denied:
            "Notifications are off. Enable them in Settings to receive new-card alerts; detected cards remain available under Cards to record."
        case .restricted:
            "Notification access is restricted. Detected cards remain available under Cards to record."
        }
    }

    private func refreshNotificationPermission() async {
        let settings = await UNUserNotificationCenter.current()
            .notificationSettings()
        notificationPermission = PaymentNotificationPermissionState(
            status: settings.authorizationStatus
        )
    }

    private func requestNotifications() async {
        guard notificationPermission.canRequest else { return }

        do {
            _ = try await CardDiscoveryNotifications.requestPermission()
        } catch {
            permissionError = error.localizedDescription
        }

        await refreshNotificationPermission()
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

    private func openNotificationSettings() async {
        guard notificationPermission.shouldOpenSettings,
              let url = URL(
                string: UIApplication.openNotificationSettingsURLString
              ) else {
            return
        }

        let opened = await UIApplication.shared.open(url)
        if !opened {
            permissionError = "Notification settings could not be opened."
        }
    }
}
