import Foundation
import CoreLocation

// MARK: - Available services

enum CentrePlaceService: String, CaseIterable, Identifiable {
    case canteen = "Canteen"
    case cafe = "Café"
    case fastFood = "Fast food"
    case bakery = "Bakery"
    case vendingMachine = "Vending machine"
    case supermarket = "Supermarket"
    case convenienceStore = "Convenience store"
    case shop = "Shop"
    case bookstore = "Bookstore"
    // Old answers only: air-con is now part of College bills.
    case airConditioning = "Air conditioning"
    case laundry = "Laundry"
    // Air-con, electricity and other charges from your college or hall.
    case collegeBills = "College bills"

    var id: String {
        rawValue
    }

    // Offered only in your own college or hall.
    var isResidential: Bool {
        self == .laundry || self == .collegeBills || self == .airConditioning
    }

    var category: String {
        switch self {
        case .canteen, .cafe, .fastFood, .bakery, .vendingMachine:
            return "Food"

        case .supermarket, .convenienceStore:
            return "Groceries"

        case .shop, .bookstore:
            return "Shopping"

        case .airConditioning, .laundry, .collegeBills:
            return "Bills"
        }
    }
}

// MARK: - College / campus grouping

enum CentrePlaceGroup: String, CaseIterable, Identifiable {
    case mc = "MC"
    case shho = "SHHO"
    case cc = "CC"
    case cwc = "CWC"
    case lws = "LWS"
    case wys = "WYS"
    case uc = "UC"
    case na = "NA"
    case shaw = "SHAW"

    // Halls outside the colleges: one pin each for laundry and bills.
    case ihouse = "IHOUSE"
    case pgh = "PGH"

    // Campus buildings and University Station shops outside the colleges.
    case cuhk = "CUHK"

    var id: String {
        rawValue
    }

    // "Morningside College"
    var name: String {
        switch self {
        case .cuhk: "CUHK campus"
        case .ihouse: "International House (I-House)"
        case .pgh: "Postgraduate Halls"
        case .shho: "S.H. Ho College"
        default: "\(shortName) College"
        }
    }

    // "Morningside", used for generic labels such as "New Asia Canteen".
    var shortName: String {
        switch self {
        case .mc: "Morningside"
        case .shho: "S.H. Ho"
        case .cc: "Chung Chi"
        case .cwc: "CW Chu"
        case .lws: "Lee Woo Sing"
        case .wys: "Wu Yee Sun"
        case .uc: "United"
        case .na: "New Asia"
        case .shaw: "Shaw"
        case .ihouse: "I-House"
        case .pgh: "PGH"
        case .cuhk: "CUHK"
        }
    }
}

// MARK: - Place definition

struct CentrePlace: Identifiable {
    // Keep this ID unchanged after adding the place.
    let id: String

    let name: String
    let group: CentrePlaceGroup

    let latitude: Double
    let longitude: Double

    // Suggestion distance, not a verified building boundary.
    let matchingRadius: CLLocationDistance

    // Only these services should be offered for this place.
    let services: [CentrePlaceService]

    // Laundry and college bills are only offered in the user's own college.
    var isResidential: Bool {
        services.allSatisfy(\.isResidential)
    }

    init(
        id: String,
        name: String,
        group: CentrePlaceGroup,
        latitude: Double,
        longitude: Double,
        matchingRadius: CLLocationDistance = 40,
        services: [CentrePlaceService]
    ) {
        self.id = id
        self.name = name
        self.group = group
        self.latitude = latitude
        self.longitude = longitude
        self.matchingRadius = matchingRadius
        self.services = services
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: latitude,
            longitude: longitude
        )
    }
}

// One answer to "What was it for?": a college or campus group and a
// service, saved in a payment as "NA — Canteen".
nonisolated struct CentrePlaceChoice: Equatable {
    let group: CentrePlaceGroup
    let service: CentrePlaceService
}

// MARK: - Location catalog

enum CentrePlaceCatalog {
    // Add new places to this list. Keep IDs unchanged once added.
    //
    // Places first came from the user's own list; the rest are from
    // OpenStreetMap (© OpenStreetMap contributors, ODbL), cross-checked
    // in Dec 2026 against CUHK's lists:
    //   https://www.fno.cuhk.edu.hk/staff/on-campus-catering-outlets/
    //   https://www.cuhk.edu.hk/english/campus/accommodation.html
    // Names are what students call a place, not always the official name.
    // Members-only clubs are left out: students cannot pay there.
    // Outlets without their own OSM pin use their building's pin.
    // Pins are usually a building's centre, so the 40 m radius is a
    // suggestion, never a boundary.

    static let bundledPlaces: [CentrePlace] = [

        // MARK: Morningside

        CentrePlace(
            id: "mc-canteen",
            name: "Morningside Canteen",
            group: .mc,
            latitude: 22.41913,
            longitude: 114.21049,
            services: [.canteen]
        ),
        CentrePlace(
            id: "mc-cafe",
            name: "Morningside Café",
            group: .mc,
            latitude: 22.41887,
            longitude: 114.21038,
            services: [.cafe]
        ),
        CentrePlace(
            id: "mc-vending-1",
            name: "Morningside Vending Machine",
            group: .mc,
            latitude: 22.41890,
            longitude: 114.21040,
            services: [.vendingMachine]
        ),
        CentrePlace(
            id: "mc-vending-2",
            name: "Morningside Vending Machine",
            group: .mc,
            latitude: 22.41907,
            longitude: 114.21044,
            services: [.vendingMachine]
        ),
        CentrePlace(
            id: "mc-residential-services",
            name: "Morningside College",
            group: .mc,
            latitude: 22.41894,
            longitude: 114.21030,
            services: [.laundry, .collegeBills]
        ),

        // MARK: S.H. Ho

        CentrePlace(
            id: "shho-canteen",
            name: "SHHO Canteen",
            group: .shho,
            latitude: 22.41819,
            longitude: 114.21024,
            services: [.canteen]
        ),
        CentrePlace(
            id: "shho-cafe",
            name: "SHHO Café",
            group: .shho,
            latitude: 22.41815,
            longitude: 114.21035,
            services: [.cafe]
        ),

        // MARK: Chung Chi

        CentrePlace(
            id: "cc-canteen",
            name: "CC Canteen",
            group: .cc,
            latitude: 22.41677,
            longitude: 114.20974,
            services: [.canteen]
        ),
        CentrePlace(
            id: "cc-staff-club",
            // Opposite the chapel. Listed as members-only, but students eat here.
            name: "Chung Chi Staff Club",
            group: .cc,
            latitude: 22.41595,
            longitude: 114.20769,
            services: [.canteen]
        ),
        CentrePlace(
            id: "cc-orchid-lodge",
            name: "Orchid Lodge",
            group: .cc,
            latitude: 22.41554,
            longitude: 114.20770,
            services: [.canteen]
        ),
        CentrePlace(
            id: "cc-lwc-cafe",
            name: "Li Wai Chun Building Café",
            group: .cc,
            latitude: 22.41488,
            longitude: 114.20724,
            services: [.cafe]
        ),
        CentrePlace(
            id: "cc-lwc-halal",
            // Officially "Li Wai Chun Building Halal Food Outlet".
            name: "Ebeneezer's",
            group: .cc,
            latitude: 22.41502,
            longitude: 114.20713,
            services: [.fastFood]
        ),
        CentrePlace(
            id: "cc-tea-house",
            // LG2, Kunkle Student Centre.
            name: "Tea House",
            group: .cc,
            latitude: 22.41735,
            longitude: 114.20868,
            services: [.canteen]
        ),
        CentrePlace(
            id: "cc-paper-coffee",
            name: "Paper & Coffee",
            group: .cc,
            latitude: 22.41715,
            longitude: 114.20883,
            services: [.cafe]
        ),
        CentrePlace(
            id: "cc-the-stage",
            name: "The Stage",
            group: .cc,
            latitude: 22.41199,
            longitude: 114.21084,
            services: [.canteen]
        ),

        // MARK: CW Chu

        CentrePlace(
            id: "cwc-canteen",
            name: "CW Chu Canteen",
            group: .cwc,
            latitude: 22.42533,
            longitude: 114.20629,
            services: [.canteen]
        ),

        // MARK: Lee Woo Sing

        CentrePlace(
            id: "lws-ws-pavilion",
            name: "WS Pavilion",
            group: .lws,
            latitude: 22.42238,
            longitude: 114.20420,
            services: [.canteen]
        ),
        CentrePlace(
            id: "lws-cafe-tolo",
            name: "Cafe Tolo",
            group: .lws,
            latitude: 22.42238,
            longitude: 114.20420,
            services: [.cafe]
        ),
        CentrePlace(
            id: "lws-harmony",
            name: "The Harmony",
            group: .lws,
            latitude: 22.42240,
            longitude: 114.20412,
            services: [.canteen]
        ),

        // MARK: Wu Yee Sun

        CentrePlace(
            id: "wys-canteen",
            // LG/F, West Block.
            name: "Wu Yee Sun Canteen",
            group: .wys,
            latitude: 22.42215,
            longitude: 114.20262,
            services: [.canteen]
        ),
        CentrePlace(
            id: "wys-staff-dining",
            // G/F, West Block.
            name: "Wu Yee Sun Staff Dining Room",
            group: .wys,
            latitude: 22.42215,
            longitude: 114.20262,
            services: [.canteen]
        ),
        CentrePlace(
            id: "wys-cafe",
            name: "Wu Yee Sun Café",
            group: .wys,
            latitude: 22.42215,
            longitude: 114.20262,
            services: [.cafe]
        ),

        // MARK: United

        CentrePlace(
            id: "uc-canteen",
            name: "United College Canteen",
            group: .uc,
            latitude: 22.42099,
            longitude: 114.20597,
            services: [.canteen]
        ),
        CentrePlace(
            id: "uc-si-yuan",
            // LG, T.C. Cheng Building.
            name: "Si Yuan Amenities Centre",
            group: .uc,
            latitude: 22.42133,
            longitude: 114.20452,
            services: [.canteen]
        ),
        CentrePlace(
            id: "uc-staff-canteen",
            name: "United College Staff Canteen",
            group: .uc,
            latitude: 22.42098,
            longitude: 114.20583,
            services: [.canteen]
        ),

        // MARK: New Asia

        CentrePlace(
            id: "na-canteen",
            name: "New Asia Canteen",
            group: .na,
            latitude: 22.42096,
            longitude: 114.20912,
            services: [.canteen]
        ),
        CentrePlace(
            id: "na-coffee-shop",
            name: "New Asia Coffee Shop",
            group: .na,
            latitude: 22.42096,
            longitude: 114.20912,
            services: [.cafe]
        ),
        CentrePlace(
            id: "na-staff-canteen",
            name: "New Asia Staff Canteen",
            group: .na,
            latitude: 22.42102,
            longitude: 114.20932,
            services: [.canteen]
        ),

        // MARK: Shaw

        CentrePlace(
            id: "shaw-canteen",
            name: "Café Shaw",
            group: .shaw,
            latitude: 22.42231,
            longitude: 114.20079,
            services: [.canteen]
        ),

        // MARK: CUHK central campus

        CentrePlace(
            id: "cuhk-yia",
            name: "YIA",
            group: .cuhk,
            latitude: 22.41643,
            longitude: 114.21089,
            services: [.cafe, .bookstore, .vendingMachine]
        ),
        CentrePlace(
            id: "cuhk-bfc-canteen",
            name: "Benjamin Franklin Centre Canteen",
            group: .cuhk,
            latitude: 22.41836,
            longitude: 114.20498,
            services: [.canteen]
        ),
        CentrePlace(
            id: "cuhk-bfc-staff-canteen",
            name: "Benjamin Franklin Centre Staff Canteen",
            group: .cuhk,
            latitude: 22.41857,
            longitude: 114.20540,
            services: [.canteen]
        ),
        CentrePlace(
            id: "cuhk-bfc-coffee-corner",
            name: "Benjamin Franklin Centre Coffee Corner",
            group: .cuhk,
            latitude: 22.41836,
            longitude: 114.20545,
            services: [.cafe]
        ),
        CentrePlace(
            id: "cuhk-women-coop",
            name: "Women Cooperative Store",
            group: .cuhk,
            latitude: 22.41828,
            longitude: 114.20556,
            services: [.fastFood]
        ),
        CentrePlace(
            id: "cuhk-fusion",
            name: "fusion",
            group: .cuhk,
            latitude: 22.41818,
            longitude: 114.20460,
            services: [.supermarket]
        ),
        CentrePlace(
            id: "cuhk-happy-corner",
            name: "CU Happy Corner",
            group: .cuhk,
            latitude: 22.41828,
            longitude: 114.20468,
            services: [.shop]
        ),
        CentrePlace(
            id: "cuhk-lsk-snack-bar",
            // LG, Lee Shau Kee Building.
            name: "Lee Shau Kee Snack Bar",
            group: .cuhk,
            latitude: 22.41948,
            longitude: 114.20369,
            services: [.fastFood]
        ),
        CentrePlace(
            id: "cuhk-untitled-coffee",
            // LG05, John Fulton Centre.
            name: "Untitled Coffee",
            group: .cuhk,
            latitude: 22.41822,
            longitude: 114.20468,
            services: [.cafe]
        ),
        CentrePlace(
            id: "cuhk-art-museum-cafe",
            // Lo Kwee Seong Pavilion.
            name: "Art Museum Café",
            group: .cuhk,
            latitude: 22.41887,
            longitude: 114.20635,
            services: [.cafe]
        ),
        CentrePlace(
            id: "cuhk-inno330",
            // LG/F, Chan Kwan Tung Inter-University Hall.
            name: "Inno330",
            group: .cuhk,
            latitude: 22.41989,
            longitude: 114.21075,
            services: [.cafe]
        ),
        CentrePlace(
            id: "cuhk-bms-subway",
            name: "Subway (Basic Medical Sciences)",
            group: .cuhk,
            latitude: 22.41955,
            longitude: 114.20855,
            services: [.fastFood]
        ),
        CentrePlace(
            id: "cuhk-bookstore",
            name: "University Bookstore",
            group: .cuhk,
            latitude: 22.41625,
            longitude: 114.21076,
            services: [.bookstore]
        ),
        CentrePlace(
            id: "cuhk-cup-corner",
            name: "CUP Corner",
            group: .cuhk,
            latitude: 22.41851,
            longitude: 114.20907,
            services: [.bookstore]
        ),

        // MARK: University Station and CUHK Medical Centre

        CentrePlace(
            id: "cuhk-station-maxims-mx",
            name: "Maxim's MX",
            group: .cuhk,
            latitude: 22.41366,
            longitude: 114.21043,
            services: [.fastFood]
        ),
        CentrePlace(
            id: "cuhk-station-maxims-cakes",
            name: "Maxim's Cakes",
            group: .cuhk,
            latitude: 22.41359,
            longitude: 114.21041,
            services: [.bakery]
        ),
        CentrePlace(
            id: "cuhk-station-hung-fook-tong",
            name: "Hung Fook Tong",
            group: .cuhk,
            latitude: 22.41353,
            longitude: 114.21040,
            services: [.fastFood]
        ),
        CentrePlace(
            id: "cuhk-station-7-eleven",
            name: "7-Eleven",
            group: .cuhk,
            latitude: 22.41346,
            longitude: 114.21038,
            services: [.convenienceStore]
        ),
        CentrePlace(
            id: "cuhk-station-tong-kee",
            name: "Tong Kee Bao Dim",
            group: .cuhk,
            latitude: 22.41312,
            longitude: 114.21028,
            services: [.bakery]
        ),
        CentrePlace(
            id: "cuhk-medical-centre-cafe",
            name: "Cafe Yuanyang",
            group: .cuhk,
            latitude: 22.41330,
            longitude: 114.21097,
            services: [.cafe]
        ),

        // MARK: College and hall buildings
        // One pin each, for laundry and college bills, offered only in
        // your own college or hall. From OpenStreetMap (the centre of the
        // college, or the hall building); Morningside's is above.

        CentrePlace(
            id: "shho-residential-services",
            name: "S.H. Ho College",
            group: .shho,
            latitude: 22.41832,
            longitude: 114.21013,
            services: [.laundry, .collegeBills]
        ),
        CentrePlace(
            id: "cc-residential-services",
            name: "Chung Chi College",
            group: .cc,
            latitude: 22.41521,
            longitude: 114.20861,
            services: [.laundry, .collegeBills]
        ),
        CentrePlace(
            id: "cwc-residential-services",
            name: "C.W. Chu College",
            group: .cwc,
            latitude: 22.42525,
            longitude: 114.20647,
            services: [.laundry, .collegeBills]
        ),
        CentrePlace(
            id: "lws-residential-services",
            name: "Lee Woo Sing College",
            group: .lws,
            latitude: 22.42242,
            longitude: 114.20434,
            services: [.laundry, .collegeBills]
        ),
        CentrePlace(
            id: "wys-residential-services",
            name: "Wu Yee Sun College",
            group: .wys,
            latitude: 22.42220,
            longitude: 114.20262,
            services: [.laundry, .collegeBills]
        ),
        CentrePlace(
            id: "uc-residential-services",
            name: "United College",
            group: .uc,
            latitude: 22.42198,
            longitude: 114.20542,
            services: [.laundry, .collegeBills]
        ),
        CentrePlace(
            id: "na-residential-services",
            name: "New Asia College",
            group: .na,
            latitude: 22.42121,
            longitude: 114.20905,
            services: [.laundry, .collegeBills]
        ),
        CentrePlace(
            id: "shaw-residential-services",
            name: "Shaw College",
            group: .shaw,
            latitude: 22.42299,
            longitude: 114.20146,
            services: [.laundry, .collegeBills]
        ),
        CentrePlace(
            id: "ihouse-residential-services",
            name: "International House (I-House)",
            group: .ihouse,
            latitude: 22.42346,
            longitude: 114.20441,
            services: [.laundry, .collegeBills]
        ),
        CentrePlace(
            id: "pgh-residential-services",
            name: "Postgraduate Halls",
            group: .pgh,
            latitude: 22.42036,
            longitude: 114.21201,
            services: [.laundry, .collegeBills]
        ),
    ]

    // MARK: - Lookup helpers

    // Every place Centre can suggest: bundled pins, spots learned from your
    // own payments, and laundry and college bills only in your college.
    static var places: [CentrePlace] {
        bundledPlaces.filter { !$0.isResidential || $0.group == HomeCollege.current }
            + LearnedPlaces.spotPlaces
    }

    // Every place, ignoring the college filter, so saved choices still resolve.
    static var allPlaces: [CentrePlace] {
        bundledPlaces + LearnedPlaces.spotPlaces
    }

    static func place(withID id: String) -> CentrePlace? {
        allPlaces.first { $0.id == id }
    }

    static func places(
        in group: CentrePlaceGroup
    ) -> [CentrePlace] {
        places.filter { $0.group == group }
    }

    // The "What was it?" chips in Edit expense: laundry and college bills
    // only for someone who lives in a college or hall.
    static func quickServices(home: CentrePlaceGroup?) -> [CentrePlaceService] {
        home == nil
            ? [.canteen, .vendingMachine]
            : [.canteen, .laundry, .collegeBills, .vendingMachine]
    }

    // Options offered in a group even with no pin nearby: a vending machine
    // anywhere, plus laundry and college bills in your own college. Never used for
    // location matching.
    static func generalPlace(in group: CentrePlaceGroup) -> CentrePlace {
        let anchor = bundledPlaces.first { $0.group == group }
        let residential: [CentrePlaceService] = group == HomeCollege.current
            ? [.laundry, .collegeBills]
            : []
        return CentrePlace(
            id: "\(group.rawValue.lowercased())-general",
            name: group.name,
            group: group,
            latitude: anchor?.latitude ?? 0,
            longitude: anchor?.longitude ?? 0,
            services: [.vendingMachine] + residential
        )
    }
}

// The college the user lives in, chosen in the Control panel.
enum HomeCollege {
    static let key = "centre.homeCollege"
    // Tests use their own suite, so they never change the app's setting.
    static var defaults: UserDefaults = .standard

    static var current: CentrePlaceGroup? {
        defaults.string(forKey: key)
            .flatMap(CentrePlaceGroup.init(rawValue:))
    }

    // In the order students know them, as on the Centre Board.
    static let colleges: [CentrePlaceGroup] = [.cc, .na, .uc, .shaw, .mc, .shho, .lws, .wys, .cwc]
    static let halls: [CentrePlaceGroup] = [.ihouse, .pgh]
    static let choices = colleges + halls

    // "Morningside", "S.H. Ho", "C.W. Chu", "International House (I-House)".
    static func label(for group: CentrePlaceGroup) -> String {
        switch group {
        case .cwc: "C.W. Chu"
        case .ihouse, .pgh: group.name
        default: group.shortName
        }
    }
}
