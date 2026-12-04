import SwiftUI
import UIKit

// Shown at the top of the Control panel and Payment Setup when
// notifications or location are off, with a way to turn them on.
struct PermissionWarnings: View {
    let permissions: OnboardingPermissions

    @Environment(\.openURL)
    private var openURL

    var body: some View {
        if permissions.notifications != .allowed || permissions.location != .allowed {
            Section {
                if permissions.notifications != .allowed {
                    row(icon: "bell.slash", tint: .red,
                        title: "Notifications are off",
                        detail: "You won't know when a payment is recorded, or when one needs a category.",
                        status: permissions.notifications,
                        allow: { Task { await permissions.requestNotifications() } })
                }
                if permissions.location != .allowed {
                    row(icon: "location.slash", tint: .blue,
                        title: "Location is off",
                        detail: "Payments are saved without a place, so Octopus payments can't be matched to a shop or canteen.",
                        status: permissions.location,
                        allow: permissions.requestLocation)
                }
            } header: {
                Text("Needs your attention")
            }
        }
    }

    private func row(
        icon: String, tint: Color, title: String, detail: String,
        status: OnboardingPermissions.Status, allow: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            IconBadge(systemName: icon, tint: tint, size: 40)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                Button(status == .denied ? "Turn On in Settings" : "Turn On") {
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
