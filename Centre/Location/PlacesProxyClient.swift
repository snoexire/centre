import CoreLocation
import Foundation

nonisolated struct PlacesProxyClient: Sendable {
    private struct Request: Encodable {
        let lat: Double
        let lng: Double
        let radius: Double
    }

    private struct Reply: Decodable {
        struct Place: Decodable {
            let id: String
            let name: String
            let distance: Double
            let type: String?
            let lat: Double?
            let lng: Double?

            var isValid: Bool {
                !id.isEmpty && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && distance >= 0
            }
        }

        let source: String
        let places: [Place]?
        // Google's count before the proxy dropped junk.
        let total: Int?
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 6
        return URLSession(configuration: configuration)
    }()

    private let endpoint: URL?
    private let session: URLSession

    init(
        proxyURL: String? = Bundle.main.object(forInfoDictionaryKey: "CentrePlacesProxyURL") as? String,
        session: URLSession = Self.session
    ) {
        self.session = session
        if let value = proxyURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !value.contains("$("), let url = URL(string: value),
           url.scheme == "https", url.host != nil {
            endpoint = url.appending(path: "v1/nearby")
        } else {
            endpoint = nil
        }
    }

    // A nil list means use Apple. Distinguish a reachable proxy requesting
    // fallback from one we couldn't reach, without retaining the response.
    @concurrent
    func lookup(near location: CLLocation, radius: Double) async -> (shops: [NearbyShop]?, online: Bool, total: Int?) {
        guard let endpoint, let id = InstallID.current() else { return (nil, false, nil) }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(id, forHTTPHeaderField: "X-Centre-Install")
        let coordinate = location.coordinate
        do {
            request.httpBody = try JSONEncoder().encode(Request(
                lat: coordinate.latitude, lng: coordinate.longitude, radius: radius
            ))
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let reply = try? JSONDecoder().decode(Reply.self, from: data),
                  reply.source == "google", let places = reply.places,
                  places.allSatisfy(\.isValid) else { return (nil, true, nil) }
            return (places.map {
                var shop = NearbyShop(
                    name: $0.name, distance: $0.distance, googlePlaceID: $0.id, source: .google,
                    latitude: $0.lat, longitude: $0.lng, category: ShopCategory.centreCategory(for: $0.type)
                )
                shop.isShop = ShopCategory.isShop(type: $0.type)
                return shop
            }, true, reply.total)
        } catch {
            return (nil, !NearbyShops.networkFailure(error), nil)
        }
    }
}
