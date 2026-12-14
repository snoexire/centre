import Foundation
import SwiftData
import Testing
@testable import Centre

@Suite("Top-ups to your own accounts", .serialized)
@MainActor
struct TopUpPayeesTests {
    private func withPayees(_ test: () throws -> Void) rethrows {
        let suite = "TopUpPayeesTests-\(UUID().uuidString)"
        let saved = TopUpPayees.defaults
        TopUpPayees.defaults = UserDefaults(suiteName: suite)!
        defer {
            TopUpPayees.defaults.removePersistentDomain(forName: suite)
            TopUpPayees.defaults = saved
        }
        try test()
    }

    @Test("A name matches whatever its order, case or punctuation")
    func sameNameAnyOrder() {
        withPayees {
            TopUpPayees.remember("KEMKAR, ANVAY ABHIJIT")
            #expect(TopUpPayees.contains("Anvay Abhijit Kemkar"))
            #expect(TopUpPayees.contains("kemkar anvay abhijit"))
            #expect(!TopUpPayees.contains("Anvay"))
            #expect(!TopUpPayees.contains("Jack Tsui"))
        }
    }

    @Test("Changing the category back forgets the name")
    func forget() {
        withPayees {
            TopUpPayees.remember("Jack Tsui")
            TopUpPayees.forget("JACK TSUI")
            #expect(!TopUpPayees.contains("Jack Tsui"))
        }
    }

    @Test("Names Centre fills in itself are never learned",
          arguments: ["Payment", "AlipayHK", "WeChat Pay", "FPS transfer", "Bank transfer", "Octopus"])
    func genericNames(name: String) {
        withPayees {
            TopUpPayees.remember(name)
            #expect(!TopUpPayees.contains(name))
        }
    }

    @Test("A screen payment to a learned name is saved as Top-up")
    func screenPaymentBecomesTopUp() throws {
        try withPayees {
            TopUpPayees.remember("KEMKAR, ANVAY ABHIJIT")
            let container = try ModelContainer(
                for: CentreExpense.self, PaymentImportEvent.self, PaymentSourceSettings.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            )
            let context = ModelContext(container)
            let notifications = PaymentImportService.notifiesPayments
            PaymentImportService.notifiesPayments = false
            defer { PaymentImportService.notifiesPayments = notifications }

            _ = try PaymentImportService.recordScreen(
                screenText: ScreenPaymentParserTests.hsbcRows,
                now: ScreenPaymentParserTests.now.addingTimeInterval(3 * 60 * 60),
                context: context
            )
            _ = try PaymentImportService.recordScreen(
                screenText: ScreenPaymentParserTests.alipaySuccess,
                now: ScreenPaymentParserTests.now, context: context
            )
            let expenses = try context.fetch(FetchDescriptor<CentreExpense>())
            #expect(expenses.first { $0.merchant == "KEMKAR, ANVAY ABHIJIT" }?.category == "Top-up")
            #expect(expenses.first { $0.merchant == "Jack Tsui" }?.category == "Transfer")
        }
    }
}
