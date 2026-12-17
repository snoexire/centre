import Dispatch
import Network
import Observation

@MainActor @Observable
final class Connectivity {
    static let shared = Connectivity()

    private let monitor = NWPathMonitor()
    private(set) var isOnline = true

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                self?.isOnline = path.status == .satisfied
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.nonauthors.centre.connectivity"))
    }
}
