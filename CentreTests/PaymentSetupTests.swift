import Foundation
import Testing
@testable import Centre

@Suite("Payment Setup")
@MainActor
struct PaymentSetupScreenTests {
    @Test("Last payment line on Payment Setup")
    func lastText() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let payment = CentreExpense(amountInCents: 3_250, merchant: "SHHO Café", category: "Food",
                                    paymentMethod: "Octopus", date: now)
        #expect(PaymentSetupView.lastText(at: now.addingTimeInterval(-120), payment: payment, now: now)
                == "Last one 2 min ago · HK$32.50 Octopus")
        #expect(PaymentSetupView.lastText(at: now.addingTimeInterval(-10), payment: nil, now: now) == "Last one just now")
    }
}
