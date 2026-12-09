import Testing
@testable import Centre

@MainActor
struct PaymentNotificationTests {
    private func payment(_ merchant: String, at place: CentrePlace? = nil) -> PaymentNotifications.Payment {
        PaymentNotifications.Payment(
            id: "x", amountInCents: 4_200, merchant: merchant,
            latitude: place?.latitude, longitude: place?.longitude, accuracy: place == nil ? nil : 10
        )
    }

    @Test func knownPlaceIsStated() {
        let merchant = ExpensePlaceAnnotation.applying(group: .mc, service: "Laundry", preserving: "Octopus purchase")
        let body = PaymentNotifications.body(for: payment(merchant))
        #expect(body == "You made a purchase at \(ExpensePlaceAnnotation.displayText(in: merchant)).")
        #expect(!body.contains("Looks like"))
    }

    @Test func locationGuessIsPhrasedAsAGuess() throws {
        let canteen = try #require(CentrePlaceCatalog.place(withID: "mc-canteen"))
        let body = PaymentNotifications.body(for: payment("Octopus purchase", at: canteen))
        #expect(body == "Looks like you made a purchase at \(canteen.group.name).")
    }

    @Test func knownCampusMerchantSuggestsItsCollege() {
        let body = PaymentNotifications.body(for: payment("FOTD"))
        #expect(body == "Looks like you made a purchase at \(CentrePlaceGroup.mc.name).")
    }

    @Test func shopNameWhenNoPlace() {
        #expect(PaymentNotifications.body(for: payment("Uniqlo")) == "You made a purchase at Uniqlo.")
        #expect(PaymentNotifications.body(for: payment("Octopus purchase")) == "You made a purchase.")
    }
}

@MainActor
struct MTRNotificationTests {
    @Test func journeyText() {
        #expect(PaymentNotifications.journey(from: "University", to: "Central") == "University → Central")
        #expect(PaymentNotifications.journey(from: nil, to: "Central") == "To Central")
        #expect(PaymentNotifications.journey(from: "University", to: nil) == "From University")
        #expect(PaymentNotifications.journey(from: "Central", to: "Central") == "To Central")
        #expect(PaymentNotifications.journey(from: nil, to: nil) == "Fare recorded")
    }
}
