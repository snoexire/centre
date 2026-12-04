import Foundation
import Testing
@testable import Centre

@Suite("Sharing learned places", .serialized)
@MainActor
struct PlaceSharingTests {
    // Called first in every test: the stores are shared statics, and a
    // synchronous test body on the main actor runs without interleaving.
    private func reset() {
        let defaults = UserDefaults(suiteName: "PlaceSharingTests")!
        LearnedMerchants.defaults = defaults
        LearnedVendingMachines.defaults = defaults
        PlaceSharing.defaults = defaults
        LearnedMerchants.forgetAll()
        LearnedVendingMachines.forgetAll()
        defaults.removeObject(forKey: PlaceSharing.snoozeKey)
        defaults.removeObject(forKey: PlaceSharing.askKey)
    }

    private func learn(_ count: Int, from start: Int = 0) {
        for index in start..<(start + count) {
            LearnedMerchants.remember(merchant: "SHOP NUMBER \(index)", group: .na, service: .canteen)
        }
    }

    @Test("Asks after five new places, and again five after Not now")
    func promptThreshold() {
        reset()
        learn(4)
        #expect(!PlaceSharing.shouldAsk)
        learn(1, from: 4)
        #expect(PlaceSharing.shouldAsk)

        PlaceSharing.snooze()
        learn(4, from: 5)
        #expect(!PlaceSharing.shouldAsk)
        learn(1, from: 9)
        #expect(PlaceSharing.shouldAsk)
    }

    @Test("Turning the prompt off stops it")
    func promptCanBeTurnedOff() {
        reset()
        PlaceSharing.defaults.set(false, forKey: PlaceSharing.askKey)
        learn(10)
        #expect(!PlaceSharing.shouldAsk)
    }

    @Test("Shared places are not sent again, but a changed choice is")
    func markShared() {
        reset()
        learn(2)
        PlaceSharing.markAllShared()
        #expect(PlaceSharing.count == 0)

        LearnedMerchants.remember(merchant: "SHOP NUMBER 0", group: .uc, service: .cafe)
        #expect(PlaceSharing.merchants.map(\.name) == ["SHOP NUMBER 0"])
    }

    @Test("The email holds only shop, college and type, and survives special characters")
    func emailContents() throws {
        reset()
        LearnedMerchants.remember(merchant: "KPay*PAPER & COFFEE, Sha Tin", group: .cc, service: .cafe)

        let body = PlaceSharing.emailBody(appVersion: "1.0 (7)")
        #expect(body.contains("• PAPER & COFFEE → CC Café"))
        #expect(!body.contains("KPay"))
        #expect(!body.contains("Sha Tin"))

        let start = try #require(body.range(of: PlaceSharing.startMarker))
        let end = try #require(body.range(of: PlaceSharing.endMarker))
        let json = Data(body[start.upperBound..<end.lowerBound].utf8)
        let report = try JSONDecoder().decode(PlaceSharing.Report.self, from: json)
        #expect(report.merchants == [.init(merchant: "PAPER & COFFEE", college: "CC", type: "Café")])

        let url = try #require(PlaceSharing.mailtoURL(appVersion: "1.0 (7)"))
        #expect(url.absoluteString.hasPrefix("mailto:\(CentreContact.email)?subject="))
        #expect(!url.absoluteString.contains("& COFFEE"))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.queryItems?.first { $0.name == "body" }?.value == body)
    }
}
