import SwiftUI
import UIKit

// Shown at the top of the Control panel and Payment Setup when
// notifications or location are off, with a way to turn them on.
struct PermissionWarnings: View {
    let permissions: OnboardingPermissions

    @Environment(\.openURL)
    private var openURL

    var body: some View {
        if Self.showsWarnings(notifications: permissions.notifications, location: permissions.location) {
            Section {
                if permissions.notifications != .allowed {
                    row(icon: "bell.slash.fill",
                        title: "Notifications are off",
                        detail: "You won't know when a payment is recorded, or when one needs a category.",
                        status: permissions.notifications,
                        allow: { Task { await permissions.requestNotifications() } })
                }
                if permissions.location != .allowed {
                    row(icon: "location.slash.fill",
                        title: "Location is off",
                        detail: "Octopus payments can't be matched to a canteen or shop.",
                        status: permissions.location,
                        allow: permissions.requestLocation)
                }
            }
        }
    }

    static func showsWarnings(
        notifications: OnboardingPermissions.Status,
        location: OnboardingPermissions.Status
    ) -> Bool {
        notifications != .allowed || location != .allowed
    }

    // Once denied, iOS won't ask again: only Settings can turn it on.
    static func buttonTitle(for status: OnboardingPermissions.Status) -> String {
        status == .denied ? "Turn On in Settings" : "Turn On"
    }

    private func row(
        icon: String, title: String, detail: String,
        status: OnboardingPermissions.Status, allow: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.moneyOwe)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                Button(Self.buttonTitle(for: status)) {
                    if status == .denied {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } else {
                        allow()
                    }
                }
                .buttonStyle(.centreSmall)
            }
        }
        .padding(.vertical, 4)
    }
}

// Keeps the warnings current when the user comes back from Settings.
struct RefreshPermissions: ViewModifier {
    let permissions: OnboardingPermissions

    @Environment(\.scenePhase)
    private var scenePhase

    func body(content: Content) -> some View {
        content
            .task { await permissions.refresh() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await permissions.refresh() } }
            }
    }
}
