import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("Known card merchants")
@MainActor
struct CampusMerchantRulesTests {
    // Merchant strings copied from real HSBC notifications in the Capture Log.
    @Test("Recognised merchants are saved with a short name, place and category",
          arguments: [
            ("KPay*SOCIAL CORNER, Ma Liu Shui, Sha Tin, New Territories", "Social Corner · Morningside Café"),
            ("KPayHKG*SOCIAL CORNER, Ma Liu Shui, Sha Tin, New Territories", "Social Corner · Morningside Café"),
            ("FOTD", "FOTD · Morningside Canteen"),
            ("IVM Technology", "IVM · Morningside Vending Machine")
          ])
    func campusMerchants(_ known: (merchant: String, shown: String)) throws {
        let expense = try recordCardPayment(merchant: known.merchant, body: "HK$21.00")
        #expect(expense.category == "Food")
        #expect(ExpensePlaceAnnotation.displayText(in: expense.merchant) == known.shown)
        #expect(ExpensePlaceAnnotation.group(in: expense.merchant) == .mc)
        #expect(expense.latitude == 22.418767)
    }

    @Test("Ebeneezer's is shown by the name students use",
          arguments: ["EBENEEZER'S KEBABS", "LI WAI CHUN HALAL FOOD OUTLET"])
    func ebeneezers(merchant: String) throws {
        let expense = try recordCardPayment(merchant: merchant, body: "HK$58.00")
        #expect(expense.category == "Food")
        #expect(ExpensePlaceAnnotation.displayText(in: expense.merchant) == "Ebeneezer's")
        #expect(ExpensePlaceAnnotation.group(in: expense.merchant) == .cc)
    }

    @Test("Keeta is food with no place")
    func keeta() throws {
        let expense = try recordCardPayment(merchant: "KEETA", body: "HK$112.90")
        #expect(expense.category == "Food")
        #expect(expense.merchant == "Keeta")
        #expect(ExpensePlaceAnnotation.place(in: expense.merchant) == nil)
        // Online payments never keep where the phone was.
        #expect(expense.latitude == nil)
        #expect(expense.longitude == nil)
        #expect(CampusMerchantAliases.isOnline(merchant: expense.merchant))
        #expect(!CampusMerchantAliases.isOnline(merchant: "FOTD"))
    }

    @Test("Unknown merchants still ask what the payment was for")
    func unknownMerchant() throws {
        let expense = try recordCardPayment(merchant: "Lucky Stationery", body: "HK$99.00")
        #expect(expense.category == "Needs details")
        #expect(expense.merchant == "Lucky Stationery")
    }

    @Test("The HK$1.00 IVM deposit is not recorded, but a real IVM purchase is")
    func ivmDeposit() throws {
        let fixture = try Fixture()
        let message = try fixture.record(merchant: "IVM Technology", body: "HK$1.00")
        #expect(message.contains("No expense recorded"))
        #expect(try fixture.context.fetch(FetchDescriptor<CentreExpense>()).isEmpty)

        _ = try fixture.record(merchant: "IVM Technology", body: "HK$15.00", minute: 1)
        let expenses = try fixture.context.fetch(FetchDescriptor<CentreExpense>())
        #expect(expenses.count == 1)
        #expect(expenses.first?.amountInCents == 1500)
    }

    @Test("Keywords match whole words only")
    func wholeWords() {
        #expect(CampusMerchantAliases.rule(for: "kpay*social corner") != nil)
        #expect(CampusMerchantAliases.rule(for: "PRIVMART") == nil)
        #expect(CampusMerchantAliases.rule(for: "KEETAWAY") == nil)
        #expect(CampusMerchantAliases.group(for: "Keeta") == nil)
        #expect(CampusMerchantAliases.group(for: "FOTD") == .mc)
    }

    // MARK: - Helpers

    private func recordCardPayment(merchant: String, body: String) throws -> CentreExpense {
        let fixture = try Fixture()
        let message = try fixture.record(merchant: merchant, body: body)
        #expect(message == "Payment saved in Centre.")
        let expenses = try fixture.context.fetch(FetchDescriptor<CentreExpense>())
        #expect(expenses.count == 1)
        return try #require(expenses.first)
    }

    @MainActor
    private final class Fixture {
        let container: ModelContainer
        let context: ModelContext
        let date = Date(timeIntervalSince1970: 1_700_000_000)

        init() throws {
            container = try ModelContainer(
                for: CentreExpense.self,
                PaymentImportEvent.self,
                PaymentSourceSettings.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            )
            context = ModelContext(container)
            let source = PaymentSourceSettings(
                notificationLabel: "HSBC",
                paymentType: "Credit card",
                recordingEnabled: true
            )
            source.hasEverEnabledRecording = true
            source.discoveryNotificationAttempted = true
            context.insert(source)
            try context.save()
        }

        func record(merchant: String, body: String, minute: Double = 0) throws -> String {
            try PaymentImportService.record(
                title: "HSBC",
                subtitle: merchant,
                body: body,
                date: date.addingTimeInterval(minute * 60),
                source: "synthetic-test",
                latitude: 22.418767,
                longitude: 114.210316,
                accuracy: 100,
                context: context
            )
        }
    }
}
