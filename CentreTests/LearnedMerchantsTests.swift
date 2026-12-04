import Foundation
import Testing
@testable import Centre

@Suite("Learned card merchants", .serialized)
@MainActor
struct LearnedMerchantsTests {
    // Called first in every test: the stores are shared statics, and a
    // synchronous test body on the main actor runs without interleaving.
    private func reset() {
        LearnedMerchants.defaults = UserDefaults(suiteName: "LearnedMerchantsTests")!
        LearnedMerchants.forgetAll()
    }

    @Test("Processor prefixes and addresses are ignored", arguments: [
        ("KPay*SOCIAL CORNER, Ma Liu Shui, Sha Tin, New Territories", "SOCIAL CORNER"),
        ("KPayHKG*Social  Corner", "SOCIAL CORNER"),
        ("Uniqlo", "UNIQLO"),
        ("OCL* Octopus Ad1806942", "OCTOPUS AD1806942")
    ])
    func normalizedNames(_ example: (merchant: String, name: String)) {
        #expect(LearnedMerchants.normalizedName(example.merchant) == example.name)
    }

    @Test("Too-short names are never learned")
    func shortNames() {
        reset()
        #expect(LearnedMerchants.normalizedName("A*B") == nil)
        LearnedMerchants.remember(merchant: "AB", group: .na, service: .canteen)
        #expect(LearnedMerchants.place(for: "AB") == nil)
    }

    @Test("A placed merchant is logged there next time, under any processor prefix")
    func learnedMerchantIsAutoClassified() throws {
        reset()
        #expect(CampusMerchantAliases.autoClassification(for: "KPay*NOODLE HOUSE, Sha Tin") == nil)

        LearnedMerchants.remember(merchant: "KPay*NOODLE HOUSE, Sha Tin", group: .na, service: .canteen)

        let result = try #require(
            CampusMerchantAliases.autoClassification(for: "KPayHKG*NOODLE HOUSE, Ma Liu Shui")
        )
        #expect(result.category == "Food")
        #expect(ExpensePlaceAnnotation.displayText(in: result.merchant) == "Noodle House · New Asia Canteen")
        #expect(CampusMerchantAliases.group(for: "NOODLE HOUSE") == .na)
    }

    @Test("A later choice replaces the earlier one")
    func laterChoiceWins() {
        reset()
        LearnedMerchants.remember(merchant: "NOODLE HOUSE", group: .na, service: .canteen)
        LearnedMerchants.remember(merchant: "NOODLE HOUSE", group: .uc, service: .cafe)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.group == .uc)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.service == .cafe)
    }

    @Test("Built-in rules still win over learned merchants")
    func builtInRulesWin() {
        reset()
        LearnedMerchants.remember(merchant: "FOTD", group: .na, service: .canteen)
        #expect(CampusMerchantAliases.group(for: "FOTD") == .mc)
    }
}
