import CoreLocation
import Testing
@testable import Centre

@Suite("Permission warnings")
@MainActor
struct PermissionWarningsTests {
    @Test("Warnings show when either permission isn't allowed")
    func showsWarnings() {
        #expect(!PermissionWarnings.showsWarnings(notifications: .allowed, location: .allowed))
        #expect(PermissionWarnings.showsWarnings(notifications: .denied, location: .allowed))
        #expect(PermissionWarnings.showsWarnings(notifications: .allowed, location: .notAsked))
        #expect(PermissionWarnings.showsWarnings(notifications: .notAsked, location: .denied))
    }

    @Test("Denied sends you to Settings; not asked yet asks in the app")
    func buttonTitle() {
        #expect(PermissionWarnings.buttonTitle(for: .denied) == "Turn On in Settings")
        #expect(PermissionWarnings.buttonTitle(for: .notAsked) == "Turn On")
    }

    @Test("Location authorisation maps to allowed, denied or not asked")
    func locationStatus() {
        #expect(OnboardingPermissions.status(.authorizedWhenInUse) == .allowed)
        #expect(OnboardingPermissions.status(.authorizedAlways) == .allowed)
        #expect(OnboardingPermissions.status(.denied) == .denied)
        #expect(OnboardingPermissions.status(.restricted) == .denied)
        #expect(OnboardingPermissions.status(.notDetermined) == .notAsked)
    }
}
