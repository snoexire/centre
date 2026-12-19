import CoreLocation
import Foundation
import MapKit

@MainActor
final class NearbyShops {
    typealias Answer = (shops: [NearbyShop], online: Bool)
    /// `total`: how many places Google returned before the proxy dropped junk.
    typealias Proxy = (CLLocation, Double) async -> (shops: [NearbyShop]?, online: Bool, total: Int?)
    typealias Apple = (CLLocation, Double, Int) async throws -> [NearbyShop]
    typealias Listed = (CLLocationCoordinate2D, Double) -> [ListedShop]

    static let shared = NearbyShops()
    private let proxy: Proxy
    private let apple: Apple
    private let listed: Listed

    init(
        proxy: @escaping Proxy = PlacesProxyClient().lookup,
        apple: @escaping Apple = NearbyBusinessLookup.shops,
        listed: @escaping Listed = NearbyShops.bundledList
    ) {
        self.proxy = proxy
        self.apple = apple
        self.listed = listed
    }

    // Centre's bundled Hong Kong shop list (Overture Maps data).
    nonisolated static func bundledList(near coordinate: CLLocationCoordinate2D, radius: Double) -> [ListedShop] {
        // A mall can hold hundreds within the radius.
        OverturePlaces.places(near: coordinate, radius: radius, limit: 300).map { place in
            ListedShop(
                name: place.name,
                otherNames: [place.nameEN, place.nameZH].compactMap { $0 }.filter { $0 != place.name },
                category: OverturePlaces.centreCategory(for: place.category),
                latitude: place.latitude, longitude: place.longitude, distance: place.distance
            )
        }
    }

    func shops(near location: CLLocation, accuracy: Double, useGoogle: Bool) async -> Answer {
        guard CentrePlaceMatcher.isUsable(accuracy: accuracy),
              CLLocationCoordinate2DIsValid(location.coordinate) else { return ([], true) }
        let radius = min(max(accuracy, 25), 100)
        let result = useGoogle ? await proxy(location, radius) : (shops: nil, online: false, total: nil)
        // Apple is asked even when Google answers: its names can be kept.
        let appleShops: [NearbyShop]
        do {
            appleShops = try await apple(location, radius, 20)
        } catch {
            if result.shops == nil {
                // Throttling is not an answer either: try again later.
                if Self.throttled(error) { return ([], false) }
                if !result.online && Self.networkFailure(error) { return ([], false) }
            }
            appleShops = []
        }
        let listedShops = listed(location.coordinate, radius)
        let merged = Self.merge(google: result.shops, googleTotal: result.total, apple: appleShops, listed: listedShops)
        let nearby = merged.filter { $0.distance >= 0 && $0.distance <= radius }
        return (Array(nearby.prefix(Self.limit)), true)
    }

    nonisolated static let limit = 30

    /// Google, when it answered, says which shops are there now. Each one
    /// takes a name Centre may keep from the same shop in Apple Maps or
    /// Centre's list. Shops only Apple or the list know are added when
    /// Google didn't answer, or when its list was likely cut short (a mall).
    nonisolated static func merge(
        google: [NearbyShop]?, googleTotal: Int? = nil, apple: [NearbyShop], listed: [ListedShop]
    ) -> [NearbyShop] {
        struct Candidate {
            var shop: NearbyShop
            let names: [String]
        }
        func same(_ a: Candidate, _ b: Candidate) -> Bool {
            guard apart(a.shop, b.shop).map({ $0 <= 80 }) ?? true else { return false }
            return a.names.contains { x in b.names.contains { MerchantNameMatcher.sameShop(x, $0) } }
        }

        var keepable = apple.map { shop in
            var shop = shop
            shop.keptName = shop.name
            return Candidate(shop: shop, names: [shop.name])
        }
        for place in listed {
            let candidate = Candidate(
                shop: NearbyShop(name: place.name, distance: place.distance, googlePlaceID: nil, source: .listed,
                                 latitude: place.latitude, longitude: place.longitude,
                                 category: place.category, keptName: place.name),
                names: [place.name] + place.otherNames
            )
            // Merge list shops into Apple's only, which keeps a mall's list fast.
            if let index = keepable.prefix(apple.count).firstIndex(where: { same($0, candidate) }) {
                if keepable[index].shop.category == nil { keepable[index].shop.category = place.category }
            } else {
                keepable.append(candidate)
            }
        }
        guard let everything = google else { return keepable.map(\.shop).sorted { $0.distance < $1.distance } }
        // Google also lists colleges, offices and community centres.
        let google = everything.filter(\.isShop)

        var used = Set<Int>()
        var result = google.map { shop -> NearbyShop in
            var shop = shop
            let google = Candidate(shop: shop, names: [shop.name])
            let matches = keepable.indices.filter { same(google, keepable[$0]) }
            used.formUnion(matches)
            if let best = matches.min(by: { first, second in
                (apart(shop, keepable[first].shop) ?? 0) < (apart(shop, keepable[second].shop) ?? 0)
            }) {
                shop.keptName = keepable[best].shop.keptName
                if shop.category == nil { shop.category = keepable[best].shop.category }
            } else if let brand = BrandMerchants.match(for: shop.name) {
                shop.keptName = brand.name
            }
            return shop
        }
        // The proxy drops fake listings, so its count can be short at a busy spot.
        if max(everything.count, googleTotal ?? 0) >= denseCount {
            result += keepable.indices.filter { !used.contains($0) }.map { keepable[$0].shop }
        }
        // Shops of a known kind first (a travel agency is rarely an Octopus
        // payment), each group nearest first.
        return result.sorted { ($0.category == nil ? 1 : 0, $0.distance) < ($1.category == nil ? 1 : 0, $1.distance) }
    }

    /// Google returns at most 20 shops. This many (after the proxy drops
    /// stops and car parks) means there were probably more.
    nonisolated static let denseCount = 15

    nonisolated private static func apart(_ a: NearbyShop, _ b: NearbyShop) -> Double? {
        guard let aLat = a.latitude, let aLng = a.longitude, let bLat = b.latitude, let bLng = b.longitude
        else { return nil }
        return CLLocation(latitude: aLat, longitude: aLng).distance(from: CLLocation(latitude: bLat, longitude: bLng))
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
