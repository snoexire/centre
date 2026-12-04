import Combine
import CoreLocation

// One-shot location request used by the place picker, the Capture Log
// test button and the admin tools.
@MainActor
final class CentreLocationTester: NSObject,
    ObservableObject,
    CLLocationManagerDelegate {

    @Published private(set) var location: CLLocation?
    @Published private(set) var isRequesting = false
    @Published private(set) var status =
        "Tap the button to test your location."

    private let manager = CLLocationManager()
    private var waitingForPermission = false
    private var timeoutTask: Task<Void, Never>?

    override init() {
        super.init()

        manager.delegate = self
        manager.desiredAccuracy =
            kCLLocationAccuracyNearestTenMeters
    }

    func requestLocation() {
        guard !isRequesting else {
            return
        }

        switch manager.authorizationStatus {
        case .notDetermined:
            waitingForPermission = true
            status = "Please allow location access."
            manager.requestWhenInUseAuthorization()

        case .authorizedWhenInUse, .authorizedAlways:
            startRequest()

        case .denied:
            status = """
            Location access is denied. Enable it in \
            Settings → Apps → Centre → Location.
            """

        case .restricted:
            status = "Location access is restricted."

        @unknown default:
            status = "Unknown location permission status."
        }
    }

    private func startRequest() {
        guard !isRequesting else {
            return
        }

        isRequesting = true
        location = nil
        status = "Getting your location…"

        manager.requestLocation()

        timeoutTask?.cancel()

        timeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(20))
            } catch {
                return
            }

            guard let self,
                  self.isRequesting else {
                return
            }

            self.manager.stopUpdatingLocation()
            self.isRequesting = false
            self.status =
                "Location request timed out. Try again."
        }
    }

    func locationManagerDidChangeAuthorization(
        _ manager: CLLocationManager
    ) {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            if waitingForPermission {
                waitingForPermission = false
                startRequest()
            }

        case .denied, .restricted:
            waitingForPermission = false
            finish()
            status = "Location access is unavailable."

        case .notDetermined:
            break

        @unknown default:
            break
        }
    }

    func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        guard isRequesting else {
            return
        }

        guard let result = locations
            .filter({ $0.horizontalAccuracy >= 0 })
            .max(by: { $0.timestamp < $1.timestamp }) else {
            finish()
            status = "No valid location was returned."
            return
        }

        let age = abs(
            result.timestamp.timeIntervalSinceNow
        )

        guard age <= 60 else {
            finish()
            location = nil
            status = """
            Only an old location was returned. \
            It was not attached to the purchase. Try again.
            """
            return
        }

        finish()
        location = result

        if result.horizontalAccuracy > 100 {
            status = """
            Recent location received, but its accuracy is \
            too broad for a confident college suggestion.
            """
        } else {
            status = "Recent location received."
        }
    }

    func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: Error
    ) {
        guard isRequesting else {
            return
        }

        finish()

        let details = error as NSError
        status = "Location failed (\(details.domain) \(details.code)): "
            + details.localizedDescription
    }

    private func finish() {
        timeoutTask?.cancel()
        timeoutTask = nil
        isRequesting = false
    }
}

