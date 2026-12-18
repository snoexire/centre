import Foundation

nonisolated struct NearbyShop: Sendable, Equatable {
    enum Source: Sendable {
        /// From Google Places; the name stays on this iPhone.
        case google
        /// From Apple Maps.
        case apple
        /// A name Centre may keep and share: from Centre's own shop list or
        /// typed by the user.
        case listed
    }

    let name: String
    let distance: Double
    let googlePlaceID: String?
    let source: Source
    var latitude: Double?
    var longitude: Double?
    /// Centre category for the shop's type, when it maps to one.
    var category: String?
    /// A name Centre may keep and share: the same shop in Apple Maps or in
    /// Centre's own shop list. Nil for a Google-only name, which stays on
    /// this iPhone.
    var keptName: String?
    /// False for a place Google says isn't a shop (a college, an office).
    var isShop = true

    init(
        name: String, distance: Double, googlePlaceID: String?, source: Source,
        latitude: Double? = nil, longitude: Double? = nil,
        category: String? = nil, keptName: String? = nil
    ) {
        self.name = name
        self.distance = distance
        self.googlePlaceID = googlePlaceID
        self.source = source
        self.latitude = latitude
        self.longitude = longitude
        self.category = category
        self.keptName = keptName
    }

    /// The name shown and saved: the shareable one when there is one.
    var displayName: String { keptName ?? name }
}

/// A shop from Centre's bundled Hong Kong list (Overture Maps data), which
/// Centre may store and share.
nonisolated struct ListedShop: Sendable, Equatable {
    let name: String
    var otherNames: [String] = []
    let category: String?
    let latitude: Double
    let longitude: Double
    let distance: Double
}
