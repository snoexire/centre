import Testing
@testable import Centre

@Suite("Beta version presentation")
@MainActor
struct CentreVersionTests {
    @Test("Version uses bundle metadata and preserves numeric values")
    func bundleVersion() {
        #expect(CentreVersion.description(info: [
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "42"
        ]) == "1.0 (42)")
    }

    @Test("Missing or invalid metadata has an explicit fallback")
    func missingVersion() {
        #expect(CentreVersion.description(info: [:]) == "Unknown (Unknown)")
        #expect(CentreVersion.description(info: [
            "CFBundleShortVersionString": 1,
            "CFBundleVersion": 2
        ]) == "Unknown (Unknown)")
    }
}
