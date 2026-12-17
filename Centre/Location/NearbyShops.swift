import CoreLocation
import Foundation
import MapKit

@MainActor
final class NearbyShops {
    typealias Answer = (shops: [NearbyShop], online: Bool)
    typealias Proxy = (CLLocation, Double) async -> (shops: [NearbyShop]?, online: Bool)
    typealias Apple = (CLLocation, Double, Int) async throws -> [NearbyShop]

    static let shared = NearbyShops()
    private let proxy: Proxy
    private let apple: Apple

    init(
        proxy: @escaping Proxy = PlacesProxyClient().lookup,
        apple: @escaping Apple = NearbyBusinessLookup.shops
    ) {
        self.proxy = proxy
        self.apple = apple
    }

    func shops(near location: CLLocation, accuracy: Double, useGoogle: Bool) async -> Answer {
        guard CentrePlaceMatcher.isUsable(accuracy: accuracy),
              CLLocationCoordinate2DIsValid(location.coordinate) else { return ([], true) }
        let radius = min(max(accuracy, 25), 100)
        let result = useGoogle ? await proxy(location, radius) : (shops: nil, online: false)
        let shops: [NearbyShop]
        if let google = result.shops {
            shops = google
        } else {
            do {
                shops = try await apple(location, radius, 10)
            } catch {
                // Throttling is not an answer either: try again later.
                if Self.throttled(error) { return ([], false) }
                return ([], result.online || !Self.networkFailure(error))
            }
        }
        let nearby = shops.filter { $0.distance >= 0 && $0.distance <= radius }
            .sorted { $0.distance < $1.distance }
        return (Array(nearby.prefix(10)), true)
    }

    // Each provider mode shares its own in-flight request and successful
    // answer for this launch. A network failure can be retried immediately.
    nonisolated private struct Lookup: Hashable {
        let id: String
        let useGoogle: Bool
    }

    private var pending: [Lookup: Task<Answer, Never>] = [:]
    private var answered: [Lookup: [NearbyShop]] = [:]

    func shops(for id: String, near location: CLLocation, useGoogle: Bool) async -> Answer {
        let key = Lookup(id: id, useGoogle: useGoogle)
        if let shops = answered[key] { return (shops, true) }
        if let task = pending[key] { return await task.value }
        let task = Task {
            await shops(near: location, accuracy: location.horizontalAccuracy, useGoogle: useGoogle)
        }
        pending[key] = task
        let answer = await task.value
        pending[key] = nil
        if answer.online { answered[key] = answer.shops }
        return answer
    }

    nonisolated static func chipCount(for shops: [NearbyShop]) -> Int {
        guard let nearest = shops.map(\.distance).min() else { return 3 }
        return shops.count(where: { $0.distance <= nearest + 15 }) >= 5 ? 6 : 3
    }

    nonisolated static func throttled(_ error: Error) -> Bool {
        if let mapError = error as? MKError, mapError.code == .loadingThrottled { return true }
        if let cause = (error as NSError).userInfo[NSUnderlyingErrorKey] as? Error {
            return throttled(cause)
        }
        return false
    }

    nonisolated static func networkFailure(_ error: Error) -> Bool {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
                 .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff:
                return true
            default:
                return false
            }
        }
        if let locationError = error as? CLError, locationError.code == .network { return true }
        if let mapError = error as? MKError, mapError.code == .serverFailure { return true }
        if let cause = (error as NSError).userInfo[NSUnderlyingErrorKey] as? Error {
            return networkFailure(cause)
        }
        return false
    }
}
