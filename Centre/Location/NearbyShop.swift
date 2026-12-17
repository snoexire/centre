import Foundation

nonisolated struct NearbyShop: Sendable, Equatable {
    enum Source: Sendable {
        case google, apple
    }

    let name: String
    let distance: Double
    let googlePlaceID: String?
    let source: Source
}
