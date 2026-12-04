import CoreLocation
import Observation
import UserNotifications

// Notification and location permission state for the startup flow.
@Observable
@MainActor
final class OnboardingPermissions: NSObject, CLLocationManagerDelegate {
    enum Status { case notAsked, allowed, denied }

    private(set) var notifications: Status = .notAsked
    private(set) var location: Status = .notAsked

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        location = Self.status(manager.authorizationStatus)
    }

    func refresh() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: notifications = .allowed
        case .denied: notifications = .denied
        default: notifications = .notAsked
        }
        location = Self.status(manager.authorizationStatus)
    }

    func requestNotifications() async {
        _ = try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound])
        await refresh()
    }

    func requestLocation() {
        manager.requestWhenInUseAuthorization()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = Self.status(manager.authorizationStatus)
        Task { @MainActor in location = status }
    }

    private nonisolated static func status(_ status: CLAuthorizationStatus) -> Status {
        switch status {
        case .authorizedAlways, .authorizedWhenInUse: .allowed
        case .denied, .restricted: .denied
        default: .notAsked
        }
    }
}
