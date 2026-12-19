import CoreLocation
import Foundation
import SQLite3
import Testing
@testable import Centre

@Suite("Overture Hong Kong shops")
struct OverturePlacesTests {
    private let langham = CLLocationCoordinate2D(latitude: 22.31835, longitude: 114.16832)
    private let databaseURL = Bundle.main.url(forResource: "HKPlaces", withExtension: "sqlite")

    @Test("Langham Place includes shops at the edge of the search circle")
    func langhamPlace() {
        let shops = OverturePlaces.places(near: langham, radius: 60, limit: 500)
        let names = shops.map(\.name)
        #expect(names.contains("Honeymoon Dessert"))
        #expect(names.contains("Sony Store Mong Kok"))
    }

    @Test("Paper & Coffee is on campus")
    func campus() {
        let point = CLLocationCoordinate2D(latitude: 22.416934, longitude: 114.209156)
        let shops = OverturePlaces.places(near: point, radius: 40, limit: 100)
        #expect(shops.contains { $0.name == "Paper & Coffee" })
    }

    @Test("Distance and limit are applied after the bounding box")
    func ordering() {
        let shops = OverturePlaces.places(near: langham, radius: 60, limit: 500)
        let distances = shops.map(\.distance)
        #expect(distances.count > 5)
        #expect(distances == distances.sorted())
        #expect(distances.allSatisfy { (0...60).contains($0) })
        // Compare ids: Core Location distances can differ in the last digits
        // between calls when tests run in parallel.
        #expect(OverturePlaces.places(near: langham, radius: 60, limit: 5).map(\.id) == shops.prefix(5).map(\.id))
        #expect(OverturePlaces.places(near: langham, radius: 60, limit: 0).isEmpty)
    }

    @Test("No shops in the ocean")
    func ocean() {
        let point = CLLocationCoordinate2D(latitude: 22.20, longitude: 114.40)
        #expect(OverturePlaces.places(near: point, radius: 100, limit: 10).isEmpty)
    }

    @Test("An absent resource or missing file is harmless")
    func missingDatabase() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for url in [nil, missing] {
            let db = OverturePlaces.Database(url: url)
            #expect(db.places(near: langham, radius: 60, limit: 5).isEmpty)
        }
        #expect(!FileManager.default.fileExists(atPath: missing.path))
    }

    @Test("Swift and the build script share the exact category mapping")
    func categoryMapping() throws {
        #expect(OverturePlaces.centreCategory(for: "restaurant") == "Food")
        #expect(OverturePlaces.centreCategory(for: "convenience_store") == "Groceries")
        #expect(OverturePlaces.centreCategory(for: "college_university") == nil)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Scripts/places/categories.json"))
        let groups = try JSONDecoder().decode([String: [String]].self, from: data)
        var expected: [String: String] = [:]
        for (centre, keys) in groups {
            for key in keys {
                #expect(expected[key] == nil)
                expected[key] = centre
            }
        }
        #expect(OverturePlaces.categories == expected)
    }

    @Test("The bundle has the licences, correct count and only mapped categories")
    func bundledDatabase() throws {
        let url = try #require(databaseURL)
        let bytes = try #require(url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(bytes <= 10_000_000)
        let licence = try #require(Bundle.main.url(forResource: "HKPlaces-LICENSE", withExtension: "txt"))
        let text = try String(contentsOf: licence, encoding: .utf8)
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY, nil)
        defer { sqlite3_close(handle) }
        try #require(status == SQLITE_OK)
        let sql = """
            SELECT category, count(*),
                   (SELECT value FROM meta WHERE key = 'count'),
                   (SELECT value FROM meta WHERE key = 'release')
            FROM places GROUP BY category
            """
        var statement: OpaquePointer?
        let result = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        try #require(result == SQLITE_OK)
        var step = sqlite3_step(statement)
        try #require(step == SQLITE_ROW)
        let expected = sqlite3_column_int(statement, 2)
        let release = try #require(sqlite3_column_text(statement, 3))
        #expect(text.contains("Release: " + String(cString: release)))
        var count: Int32 = 0
        while step == SQLITE_ROW {
            let category = String(cString: sqlite3_column_text(statement, 0))
            #expect(OverturePlaces.centreCategory(for: category) != nil)
            count += sqlite3_column_int(statement, 1)
            step = sqlite3_step(statement)
        }
        #expect(step == SQLITE_DONE)
        #expect(count == expected)
    }

    @Test("A 60 metre search in Mong Kok takes under 20 ms")
    func queryTime() {
        let database = OverturePlaces.Database(url: databaseURL)
        let start = ContinuousClock.now
        let shops = database.places(near: langham, radius: 60, limit: 10)
        let elapsed = start.duration(to: .now)
        #expect(shops.count == 10)
        print("Langham Place search took \(elapsed)")
        #expect(elapsed < .milliseconds(20))
    }
}
