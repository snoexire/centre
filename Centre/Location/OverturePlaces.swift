import CoreLocation
import Foundation
import SQLite3

nonisolated struct OverturePlace: Sendable, Equatable {
    let id: String
    let name: String
    let nameEN: String?
    let nameZH: String?
    let category: String
    let latitude: Double
    let longitude: Double
    let distance: Double
}

nonisolated enum OverturePlaces {
    private static let database = Database(url: Bundle.main.url(forResource: "HKPlaces", withExtension: "sqlite"))

    /// Places within radius metres, nearest first, at most limit.
    static func places(near coordinate: CLLocationCoordinate2D, radius: Double, limit: Int) -> [OverturePlace] {
        database.places(near: coordinate, radius: radius, limit: limit)
    }

    static func centreCategory(for overtureCategory: String) -> String? {
        categories[overtureCategory]
    }

    static let categories = [
    // Begin generated categories (Scripts/places/categories.json)
        "alcoholic_beverage_venue": "Food",
        "amusement_attraction": "Entertainment",
        "amusement_park": "Entertainment",
        "animal_and_pet_store": "Shopping",
        "aquarium": "Entertainment",
        "arcade": "Entertainment",
        "arts_crafts_and_hobby_store": "Shopping",
        "bar": "Food",
        "behavioral_or_mental_health_clinic": "Health",
        "books_music_and_video_store": "Shopping",
        "brewery": "Food",
        "cafe": "Food",
        "casual_eatery": "Food",
        "coffee_shop": "Food",
        "comedy_club": "Entertainment",
        "complementary_and_alternative_medicine": "Health",
        "convenience_store": "Groceries",
        "dance_club": "Entertainment",
        "dental_clinic": "Health",
        "department_store": "Shopping",
        "discount_store": "Shopping",
        "electronics_store": "Shopping",
        "farmers_market": "Groceries",
        "fashion_and_apparel_store": "Shopping",
        "fast_food_restaurant": "Food",
        "fitness_studio": "Entertainment",
        "flowers_and_gifts_store": "Shopping",
        "food_and_beverage_store": "Groceries",
        "food_and_drink": "Food",
        "food_court": "Food",
        "food_service": "Food",
        "food_truck_stand": "Food",
        "gaming_venue": "Entertainment",
        "golf_course": "Entertainment",
        "gym": "Entertainment",
        "hardware_home_and_garden_store": "Shopping",
        "lounge": "Food",
        "market": "Groceries",
        "movie_theater": "Entertainment",
        "museum": "Entertainment",
        "music_venue": "Entertainment",
        "musical_instrument_and_pro_audio_store": "Shopping",
        "nightlife_venue": "Entertainment",
        "non_alcoholic_beverage_venue": "Food",
        "office_supply_store": "Shopping",
        "outpatient_care_facility": "Health",
        "pediatric_clinic": "Health",
        "performing_arts_venue": "Entertainment",
        "personal_care_and_beauty_store": "Shopping",
        "pharmacy_and_drug_store": "Health",
        "physical_medicine_and_rehabilitation": "Health",
        "planetarium": "Entertainment",
        "primary_care_or_general_clinic": "Health",
        "reproductive_perinatal_and_womens_care": "Health",
        "restaurant": "Food",
        "second_hand_store": "Shopping",
        "shopping": "Shopping",
        "shopping_mall": "Shopping",
        "skating_rink": "Entertainment",
        "smoothie_juice_bar": "Food",
        "specialized_health_care": "Health",
        "specialty_store": "Shopping",
        "sport_court": "Entertainment",
        "sport_field": "Entertainment",
        "sport_or_fitness_facility": "Entertainment",
        "sport_or_recreation_club": "Entertainment",
        "sporting_goods_store": "Shopping",
        "sports_and_recreation": "Entertainment",
        "stadium_arena": "Entertainment",
        "superstore": "Groceries",
        "swimming_pool": "Entertainment",
        "theatre_venue": "Entertainment",
        "toys_and_games_store": "Shopping",
        "vehicle_parts_store": "Shopping",
        "vision_or_eye_care_clinic": "Health",
        "warehouse_club_store": "Shopping",
        "zoo": "Entertainment",
    // End generated categories
    ]
}

extension OverturePlaces {
    // FULLMUTEX serializes access to the shared read-only connection.
    // Each query owns its statement until it finishes reading the rows.
    nonisolated final class Database: @unchecked Sendable {
        private let connection: OpaquePointer?

        init(url: URL?) {
            var handle: OpaquePointer?
            let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
            guard let url, sqlite3_open_v2(url.path, &handle, flags, nil) == SQLITE_OK else {
                sqlite3_close(handle)
                connection = nil
                return
            }
            connection = handle
        }

        deinit {
            sqlite3_close(connection)
        }

        func places(near coordinate: CLLocationCoordinate2D, radius: Double, limit: Int) -> [OverturePlace] {
            guard let connection, CLLocationCoordinate2DIsValid(coordinate),
                  radius.isFinite, radius >= 0, limit > 0 else { return [] }

            let sql = """
                SELECT id, name, name_en, name_zh, category, lat, lng FROM places
                WHERE lat BETWEEN ? AND ? AND lng BETWEEN ? AND ?
                """
            var query: OpaquePointer?
            guard sqlite3_prepare_v2(connection, sql, -1, &query, nil) == SQLITE_OK,
                  let query else { return [] }
            defer { sqlite3_finalize(query) }

            // Round the box outwards, then use Core Location for the exact cutoff.
            let lat = coordinate.latitude
            let lng = coordinate.longitude
            let deltaLat = radius / 110_000
            let maxLatitude = abs(lat) + deltaLat
            let deltaLng = maxLatitude >= 90 ? 360 : deltaLat / cos(maxLatitude * .pi / 180)
            sqlite3_bind_double(query, 1, lat - deltaLat)
            sqlite3_bind_double(query, 2, lat + deltaLat)
            sqlite3_bind_double(query, 3, lng - deltaLng)
            sqlite3_bind_double(query, 4, lng + deltaLng)

            func text(_ column: Int32) -> String? {
                guard let value = sqlite3_column_text(query, column) else { return nil }
                return String(cString: value)
            }

            let origin = CLLocation(latitude: lat, longitude: lng)
            var matches: [OverturePlace] = []
            while sqlite3_step(query) == SQLITE_ROW {
                let latitude = sqlite3_column_double(query, 5)
                let longitude = sqlite3_column_double(query, 6)
                let distance = origin.distance(from: CLLocation(latitude: latitude, longitude: longitude))
                guard distance <= radius, let id = text(0), let name = text(1),
                      let category = text(4) else { continue }
                matches.append(OverturePlace(
                    id: id, name: name, nameEN: text(2), nameZH: text(3), category: category,
                    latitude: latitude, longitude: longitude, distance: distance
                ))
            }
            matches.sort { ($0.distance, $0.id) < ($1.distance, $1.id) }
            return Array(matches.prefix(limit))
        }
    }
}
