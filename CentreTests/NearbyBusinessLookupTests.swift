import Testing
@testable import Centre

@Suite("Nearby business lookup")
struct NearbyBusinessLookupTests {
    @Test("The closest business wins regardless of result order")
    func closestBusiness() {
        #expect(NearbyBusinessLookup.nearest([
            ("Bakery", 55), ("Cafe", 8), ("Market", 25)
        ]) == "Cafe")
    }

    @Test("Missing and blank names are skipped")
    func skipsBlankNames() {
        #expect(NearbyBusinessLookup.nearest([
            (nil, 1), ("", 2), (" \n\t", 3), ("  Market  ", 4)
        ]) == "Market")
        #expect(NearbyBusinessLookup.nearest([(nil, 1), (" ", 2)]) == nil)
    }

    @Test("No results give no name")
    func noResults() {
        #expect(NearbyBusinessLookup.nearest([]) == nil)
    }
}
