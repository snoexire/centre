import Foundation
import Testing
@testable import Centre

@Suite("Learned card merchants", .serialized)
@MainActor
struct LearnedMerchantsTests {
    // Called first in every test: the stores are shared statics, and a
    // synchronous test body on the main actor runs without interleaving.
    private func reset() {
        let defaults = UserDefaults(suiteName: "LearnedMerchantsTests")!
        LearnedMerchants.defaults = defaults
        LearnedVendingMachines.defaults = defaults
        HomeCollege.defaults = defaults
        LearnedMerchants.forgetAll()
    }

    private func answer(
        _ merchant: String = "NOODLE HOUSE",
        group: CentrePlaceGroup = .na,
        service: CentrePlaceService = .canteen,
        times: Int = 1
    ) {
        for _ in 0..<times {
            LearnedMerchants.remember(merchant: merchant, group: group, service: service)
        }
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
        answer("AB", times: 3)
        #expect(LearnedMerchants.place(for: "AB") == nil)
        #expect(LearnedMerchants.unsent.isEmpty)
    }

    @Test("Three matching choices are needed across processor prefixes and addresses")
    func learnedMerchantIsAutoClassified() throws {
        reset()
        let merchant = "KPayHKG*NOODLE HOUSE, Ma Liu Shui"
        for name in ["KPay*Noodle House, Sha Tin", "NOODLE  HOUSE"] {
            answer(name)
            #expect(LearnedMerchants.place(for: merchant) == nil)
            #expect(CampusMerchantAliases.autoClassification(for: merchant) == nil)
            #expect(CampusMerchantAliases.group(for: merchant) == nil)
        }

        answer()
        let place = try #require(LearnedMerchants.place(for: merchant))
        #expect(place.group == .na)
        #expect(place.service == .canteen)
        let result = try #require(CampusMerchantAliases.autoClassification(for: merchant))
        #expect(result.category == "Food")
        #expect(ExpensePlaceAnnotation.displayText(in: result.merchant) == "Noodle House · New Asia Canteen")
        #expect(CampusMerchantAliases.group(for: merchant) == .na)
    }

    @Test("A confirmed answer stays until its last vote is gone")
    func corrections() {
        reset()
        answer(times: 3)
        for _ in 1...2 {
            answer("KPay*Noodle House", group: .uc, service: .cafe)
            #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.group == .na)
            #expect(LearnedMerchants.unsent.isEmpty)
        }
        answer(group: .uc, service: .cafe)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.group == .uc)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.service == .cafe)
        #expect(LearnedMerchants.unsent.map(\.group) == [.uc])

        // The old answer starts from scratch after reaching zero.
        answer()
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.group == .uc)
    }

    @Test("Changing only the service or only the group also subtracts a vote")
    func differentAnswers() {
        reset()
        answer(times: 3)
        answer(service: .cafe)
        answer(group: .uc)
        answer(service: .shop)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE") == nil)
    }

    @Test("Highest count wins, then the latest choice breaks ties")
    func bestAnswer() {
        reset()
        answer(times: 7)
        answer(service: .cafe, times: 3)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.service == .canteen)

        answer("TIE", times: 6)
        answer("TIE", service: .cafe, times: 3)
        #expect(LearnedMerchants.place(for: "TIE")?.service == .cafe)
    }

    @Test("Built-in rules still win over confirmed merchants")
    func builtInRulesWin() throws {
        reset()
        answer("FOTD", times: 3)
        #expect(LearnedMerchants.place(for: "FOTD")?.group == .na)
        #expect(CampusMerchantAliases.group(for: "FOTD") == .mc)
        let result = try #require(CampusMerchantAliases.autoClassification(for: "FOTD"))
        #expect(ExpensePlaceAnnotation.group(in: result.merchant) == .mc)
    }

    @Test("Legacy entries keep their place and upload status after a new save")
    func legacyEntries() {
        reset()
        let old = """
        [{"name":"NOODLE HOUSE","group":"NA","service":"Canteen"},
         {"name":"TEA SHOP","group":"UC","service":"Café","sentAt":12345}]
        """
        LearnedMerchants.defaults.set(Data(old.utf8), forKey: LearnedMerchants.key)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.group == .na)
        #expect(LearnedMerchants.unsent.map(\.name) == ["NOODLE HOUSE"])
        answer(service: .cafe)
        #expect(LearnedMerchants.unsent.isEmpty)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.service == .canteen)
        #expect(LearnedMerchants.place(for: "TEA SHOP")?.service == .cafe)
    }

    @Test("Only unsent answers with at least three current votes can be reported")
    func pendingReports() {
        reset()
        answer(times: 2)
        #expect(LearnedMerchants.unsent.isEmpty)
        answer()
        answer("TEA SHOP", times: 4)
        answer("BAKERY")
        let pending = LearnedMerchants.unsent
        #expect(pending.map(\.name) == ["NOODLE HOUSE", "TEA SHOP"])
        LearnedMerchants.markSent(pending)
        answer()
        #expect(LearnedMerchants.unsent.isEmpty)
        answer(service: .cafe, times: 3)
        #expect(LearnedMerchants.unsent.map(\.service) == [.cafe])
    }

    @Test("The cap drops the oldest weak answer before an older confirmed one")
    func entryLimit() {
        reset()
        answer(times: 3)
        for number in 1...LearnedMerchants.maximumCount {
            answer("SHOP \(number)")
        }
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.group == .na)
        answer("SHOP 2", times: 2)
        #expect(LearnedMerchants.place(for: "SHOP 2")?.group == .na)
        answer("SHOP 1", times: 2)
        #expect(LearnedMerchants.place(for: "SHOP 1") == nil)
    }

    private func cardDraft() -> ExpenseEditingDraft {
        var draft = ExpenseEditingDraft.empty()
        draft.paymentMethod = "Credit card"
        draft.merchant = "KPay*Noodle House"
        return draft
    }

    // One more matching answer must still fall short, and the next must confirm.
    private func expectOneVote(group: CentrePlaceGroup, service: CentrePlaceService) {
        answer(group: group, service: service)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE") == nil)
        answer(group: group, service: service)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.group == group)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE")?.service == service)
    }

    @Test("One classification and two amount edits leave the original vote untouched")
    func unchangedPlace() throws {
        reset()
        answer()
        let before = try #require(LearnedMerchants.defaults.data(forKey: LearnedMerchants.key))
        let selection = ExpensePlaceSelection(place: "NA — Canteen")
        let original = try #require(ExpenseEditor.selectedService(in: selection))
        #expect(ExpenseEditor.placeToLearn(original: original, saved: original) == nil)
        #expect(ExpenseEditor.placeToLearn(original: original, saved: nil) == nil)

        var saved = selection.applying(to: cardDraft())
        for amount in [1500, 2000] {
            saved.amountInCents = amount
            ExpenseEditor.learnFromSave(saved, selection: selection, original: original)
        }
        #expect(LearnedMerchants.defaults.data(forKey: LearnedMerchants.key) == before)
        #expect(LearnedMerchants.place(for: "NOODLE HOUSE") == nil)
    }

    @Test("Reselecting the same group and service under a different display name adds no vote")
    func equivalentPlaces() throws {
        reset()
        let original = try #require(ExpenseEditor.selectedService(in: .init(place: "NA — Canteen")))
        var selection = ExpensePlaceSelection()
        selection.selectVenue(id: "na-canteen")
        let saved = selection.applying(to: cardDraft())
        let reopened = ExpensePlaceSelection(place: ExpensePlaceAnnotation.place(in: saved.merchant))
        for choice in [selection, reopened] {
            let place = try #require(ExpenseEditor.selectedService(in: choice))
            #expect(ExpenseEditor.placeToLearn(original: original, saved: place) == nil)
            ExpenseEditor.learnFromSave(saved, selection: choice, original: original)
        }
        #expect(LearnedMerchants.defaults.data(forKey: LearnedMerchants.key) == nil)
    }

    @Test("Changing just the service or just the group gives the new answer one vote",
          arguments: [("NA — Laundry", CentrePlaceGroup.na, CentrePlaceService.laundry),
                      ("UC — Canteen", .uc, .canteen)])
    func changedPlace(_ example: (text: String, group: CentrePlaceGroup, service: CentrePlaceService)) throws {
        reset()
        answer()
        let original = try #require(ExpenseEditor.selectedService(in: .init(place: "NA — Canteen")))
        let selection = ExpensePlaceSelection(place: example.text)
        let place = ExpenseEditor.selectedService(in: selection)
        let expected = ExpenseEditor.MerchantPlace(group: example.group, service: example.service)
        #expect(ExpenseEditor.placeToLearn(original: original, saved: place) == expected)
        ExpenseEditor.learnFromSave(selection.applying(to: cardDraft()), selection: selection, original: original)
        expectOneVote(group: example.group, service: example.service)
    }

    @Test("Adding a first place to an existing payment gives it one vote")
    func firstPlaceOnEdit() {
        reset()
        let original = ExpenseEditor.selectedService(in: ExpensePlaceSelection())
        let selection = ExpensePlaceSelection(place: "NA — Canteen")
        let place = ExpenseEditor.selectedService(in: selection)
        #expect(ExpenseEditor.placeToLearn(original: original, saved: place)
                == ExpenseEditor.MerchantPlace(group: .na, service: .canteen))
        var draft = cardDraft()
        draft.paymentMethod = "Debit card"
        ExpenseEditor.learnFromSave(selection.applying(to: draft), selection: selection, original: original)
        expectOneVote(group: .na, service: .canteen)
    }

    @Test("A new card payment with a chosen venue gives it one vote")
    func newExpense() {
        reset()
        var selection = ExpensePlaceSelection()
        selection.selectVenue(id: "na-canteen")
        ExpenseEditor.learnFromSave(selection.applying(to: cardDraft()), selection: selection, original: nil)
        expectOneVote(group: .na, service: .canteen)
    }

    @Test("The editor skips Octopus, online, missing and ambiguous choices")
    func editorSkipsIneligiblePayments() {
        reset()
        var draft = ExpenseEditingDraft.empty()
        var selection = ExpensePlaceSelection()
        selection.selectVenue(id: "na-canteen")
        draft.merchant = "NOODLE HOUSE"
        ExpenseEditor.learnFromSave(selection.applying(to: draft), selection: selection, original: nil)
        draft.paymentMethod = "Cash"
        ExpenseEditor.learnFromSave(selection.applying(to: draft), selection: selection, original: nil)
        draft.paymentMethod = "Credit card"
        for name in ["Keeta", "", "Octopus purchase"] {
            draft.merchant = name
            ExpenseEditor.learnFromSave(selection.applying(to: draft), selection: selection, original: nil)
        }
        draft.merchant = "NOODLE HOUSE"
        selection.selectVenue(id: "cuhk-yia")
        ExpenseEditor.learnFromSave(selection.applying(to: draft), selection: selection, original: nil)
        for place in [nil, "NA", "Central", "New Asia Canteen Annex"] {
            let incomplete = ExpensePlaceSelection(place: place)
            ExpenseEditor.learnFromSave(incomplete.applying(to: draft), selection: incomplete, original: nil)
        }
        #expect(LearnedMerchants.defaults.data(forKey: LearnedMerchants.key) == nil)
    }
}
