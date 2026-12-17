import Foundation
import SwiftData
import Testing
@testable import Centre

// Screen text as Shortcuts' "Extract Text from Image" gives it: one line per
// piece of text, in reading order. The first two are real AlipayHK screens.
@Suite("Payments from screen text")
struct ScreenPaymentParserTests {
    static let now = Calendar.current.date(
        from: DateComponents(year: 2026, month: 12, day: 14, hour: 17, minute: 46, second: 40)
    )!

    static let alipaySuccess = """
    5:46
    LTE 5
    Successful Transfer
    HKD
    1.00
    Payment Method
    HKD Balance
    Payee
    Jack Tsui (TSUI, C** T***)
    Receiving Account
    852-56****57
    Notify Friend
    Jack Tsui (TSUI, C** ...
    852-56****57
    Notify
    Done
    """

    static let alipayHistory = """
    5:47
    LTE 5
    Sent to Jack Tsui
    -HKD 1.00
    Successful
    Edit name
    Recipient’s account
    852-56****57
    Remarks
    Centre test
    Payment method
    HKD balance
    Balance remaining
    HKD 44.00
    Submission time
    14/12/26 17:46:24
    Transaction no.
    2026121419054006100560028
    619969
    Export Transaction Records
    *The final payment method is subject to the payment page.
    Transfer again
    """

    // How the iPhone actually read the success screen: the left column of
    // labels first, then the column of values.
    static let alipaySuccessColumns = """
    7:38
    Successful Transfer
    HKD
    1.00
    Payment Method
    Payee
    Receiving Account
    HKD Balance
    Jack Tsui (TSUI, C** T***)
    852-56****57
    Notify Friend
    Jack Tsui (TSUI, C** ...
    852-56****57
    Notify
    Done
    """

    @Test("Labels and values read as two columns still find the payee")
    func alipaySuccessColumnsScreen() throws {
        let payment = try #require(ScreenPaymentParser.parse(Self.alipaySuccessColumns, date: Self.now))
        #expect(payment.merchant == "Jack Tsui")
        #expect(payment.amountInCents == 100)
        #expect(payment.paymentMethod == "Alipay")
    }

    @Test("A label is never taken as the payee")
    func labelNotPayee() throws {
        let screen = """
        Payment successful
        HK$20.00
        Payee
        Receiving Account
        """
        let payment = try #require(ScreenPaymentParser.parse(screen, date: Self.now))
        #expect(payment.merchant != "Receiving Account")
    }

    @Test("AlipayHK success screen: amount, payee without the masked name, now")
    func alipaySuccessScreen() throws {
        let result = try #require(ScreenPaymentParser.read(Self.alipaySuccess, now: Self.now))
        #expect(result.payment.amountInCents == 100)
        #expect(result.payment.merchant == "Jack Tsui")
        #expect(result.payment.paymentMethod == "Alipay")
        #expect(result.payment.category == "Transfer")
        #expect(result.payment.date == Self.now)
        #expect(!result.dateFromScreen)
        #expect(result.reference == nil)
    }

    @Test("AlipayHK history screen: skips the balance, uses the screen's time and number")
    func alipayHistoryScreen() throws {
        let result = try #require(ScreenPaymentParser.read(Self.alipayHistory, now: Self.now))
        #expect(result.payment.amountInCents == 100)
        #expect(result.payment.merchant == "Jack Tsui")
        #expect(result.payment.paymentMethod == "Alipay")
        #expect(result.dateFromScreen)
        #expect(Self.now.timeIntervalSince(result.payment.date) == 16)
        #expect(result.reference == "2026121419054006100560028619969")
    }

    @Test("Label and value read as one line")
    func labelOnSameLine() throws {
        let screen = """
        Successful Transfer
        HKD 1.00
        Payment Method HKD Balance
        Payee Jack Tsui (TSUI, C** T***)
        """
        let payment = try #require(ScreenPaymentParser.parse(screen, date: Self.now))
        #expect(payment.amountInCents == 100)
        #expect(payment.merchant == "Jack Tsui")
    }

    // HSBC's transfer confirmation, read row by row and as two columns.
    static let hsbcRows = """
    7:56
    Confirmation
    Thank you
    Your transfer has successfully gone through.
    You can save this confirmation for future
    reference by using the share icon on the top
    right of your screen.
    From
    HSBC One HKD Savings
    804-783264-833
    To
    KEMKAR, ANVAY ABHIJIT(ALIPAY )
    948 - Alipay Financial Services (HK) Limited
    731362078348
    Amount
    10.00 HKD
    Fees
    Waived
    Transfer date
    Now
    Reference number
    NC1468928858
    Date and time
    14 Dec 2026
    19:55 HKT
    Make another transfer
    """

    static let hsbcColumns = """
    7:56
    Confirmation
    Thank you
    Your transfer has successfully gone through.
    From
    To
    Amount
    Fees
    Transfer date
    Reference number
    Date and time
    HSBC One HKD Savings
    804-783264-833
    KEMKAR, ANVAY ABHIJIT(ALIPAY )
    948 - Alipay Financial Services (HK) Limited
    731362078348
    10.00 HKD
    Waived
    Now
    NC1468928858
    14 Dec 2026
    19:55 HKT
    Make another transfer
    """

    @Test("HSBC confirmation: amount after the number, bank not Alipay, its own time",
          arguments: [Self.hsbcRows, Self.hsbcColumns])
    func hsbcConfirmation(screen: String) throws {
        let result = try #require(ScreenPaymentParser.read(screen, now: Self.now.addingTimeInterval(3 * 60 * 60)))
        #expect(result.payment.amountInCents == 1_000)
        #expect(result.payment.paymentMethod == "Bank transfer")
        #expect(result.payment.merchant == "KEMKAR, ANVAY ABHIJIT")
        #expect(result.payment.category == "Transfer")
        #expect(result.dateFromScreen)
        let parts = Calendar.current.dateComponents([.day, .hour, .minute], from: result.payment.date)
        #expect(parts.day == 14 && parts.hour == 19 && parts.minute == 55)
    }

    @Test("A shop payment in Chinese")
    func chineseShop() throws {
        let screen = """
        支付寶
        付款成功
        HK$ 45
        商戶：
        大學茶餐廳
        返回首頁
        """
        let payment = try #require(ScreenPaymentParser.parse(screen, date: Self.now))
        #expect(payment.paymentMethod == "Alipay")
        #expect(payment.amountInCents == 4500)
        #expect(payment.merchant == "大學茶餐廳")
        #expect(payment.category == "Needs details")
    }

    @Test("A bank FPS transfer is recorded as FPS")
    func bankFPS() throws {
        let screen = """
        HSBC HK
        Transfer successful
        HKD 250.00
        To
        Chan Tai Man
        FPS ID 1234567
        Reference no. FRN20261214ABC123
        """
        let result = try #require(ScreenPaymentParser.read(screen, now: Self.now))
        #expect(result.payment.paymentMethod == "FPS")
        #expect(result.payment.amountInCents == 25_000)
        #expect(result.payment.merchant == "Chan Tai Man")
        #expect(result.reference == "FRN20261214ABC123")
    }

    @Test("An unknown app still records, with no name for the method")
    func unknownApp() throws {
        let screen = """
        Payment completed
        $1,234.50
        """
        let payment = try #require(ScreenPaymentParser.parse(screen, date: Self.now))
        #expect(payment.amountInCents == 123_450)
        #expect(payment.paymentMethod == "Other")
        #expect(payment.merchant == "Payment")
    }

    @Test("Nothing is recorded without a success word, or on a failed payment",
          arguments: [
            "AlipayHK\nHKD Balance\nHKD 44.00\nTransactions",
            "Payment failed\nHK$45.00\nMerchant\nTea House",
            "Transfer pending\nHKD 10.00",
            "支付失敗\nHK$45.00"
          ])
    func noPayment(screen: String) {
        #expect(ScreenPaymentParser.parse(screen, date: Self.now) == nil)
    }

    @Test("A balance is never taken as the amount paid")
    func balanceOnly() {
        let screen = """
        Successful
        Balance remaining
        HKD 44.00
        """
        #expect(ScreenPaymentParser.parse(screen, date: Self.now) == nil)
    }

    @Test("Amounts in another currency are skipped")
    func foreignCurrency() {
        let screen = """
        Payment successful
        US$12.00
        RMB 30.00
        """
        #expect(ScreenPaymentParser.parse(screen, date: Self.now) == nil)
    }

    @Test("A date in the future or long ago isn't used")
    func implausibleDates() throws {
        let screen = """
        Successful
        HKD 5.00
        Submission time
        14/12/27 10:00:00
        """
        let result = try #require(ScreenPaymentParser.read(screen, now: Self.now))
        #expect(!result.dateFromScreen)
        #expect(result.payment.date == Self.now)
    }
}

@Suite("Recording payments from screen text", .serialized)
@MainActor
struct ScreenPaymentImportTests {
    private let now = ScreenPaymentParserTests.now

    @Test("A transfer from a screen is saved, without a location")
    func savesTransfer() throws {
        let context = try makeContext()
        let message = try withoutNotifications {
            try PaymentImportService.recordScreen(
                screenText: ScreenPaymentParserTests.alipaySuccess,
                latitude: 22.42, longitude: 114.2, accuracy: 10,
                now: now, context: context
            )
        }
        #expect(message == "Payment saved in Centre.")
        let expense = try #require(try context.fetch(FetchDescriptor<CentreExpense>()).first)
        #expect(expense.amountInCents == 100)
        #expect(expense.merchant == "Jack Tsui")
        #expect(expense.paymentMethod == "Alipay")
        #expect(expense.latitude == nil)
    }

    @Test("The success screen and the same payment from history are saved once")
    func bothScreensOnce() throws {
        let context = try makeContext()
        try withoutNotifications {
            _ = try PaymentImportService.recordScreen(
                screenText: ScreenPaymentParserTests.alipaySuccess, now: now, context: context
            )
            let again = try PaymentImportService.recordScreen(
                screenText: ScreenPaymentParserTests.alipayHistory,
                now: now.addingTimeInterval(60), context: context
            )
            #expect(again == PaymentImportService.screenAlreadyRecorded)
            let repeatTap = try PaymentImportService.recordScreen(
                screenText: ScreenPaymentParserTests.alipaySuccess, now: now, context: context
            )
            #expect(repeatTap == PaymentImportService.screenAlreadyRecorded)
        }
        #expect(try context.fetch(FetchDescriptor<CentreExpense>()).count == 1)
    }

    @Test("Column-read success screen and the history screen are saved once")
    func columnsAndHistoryOnce() throws {
        let context = try makeContext()
        try withoutNotifications {
            _ = try PaymentImportService.recordScreen(
                screenText: ScreenPaymentParserTests.alipaySuccessColumns,
                now: now.addingTimeInterval(60), context: context
            )
            let again = try PaymentImportService.recordScreen(
                screenText: ScreenPaymentParserTests.alipayHistory,
                now: now.addingTimeInterval(120), context: context
            )
            #expect(again == PaymentImportService.screenAlreadyRecorded)
        }
        let expenses = try context.fetch(FetchDescriptor<CentreExpense>())
        #expect(expenses.count == 1)
        #expect(expenses.first?.merchant == "Jack Tsui")
    }

    @Test("An undated screen never keeps a location")
    func undatedShop() throws {
        let context = try makeContext()
        try withoutNotifications {
            _ = try PaymentImportService.recordScreen(
                screenText: "AlipayHK\nPayment successful\nHK$45.00\nMerchant\nTea House",
                latitude: 22.42, longitude: 114.2, accuracy: 10,
                now: now, context: context
            )
        }
        let expense = try #require(try context.fetch(FetchDescriptor<CentreExpense>()).first)
        #expect(expense.latitude == nil)
        #expect(expense.longitude == nil)
        #expect(expense.category == "Needs details")
    }

    @Test("Only a fresh timestamp on screen can keep a Shortcut location", arguments: [
        ("17:45:40", true), ("17:44:40", true), ("17:41:40", false), ("17:49:40", false)
    ])
    func datedShop(time: String, keepsLocation: Bool) throws {
        let context = try makeContext()
        let screen = "AlipayHK\nPayment successful\nHK$45.00\nMerchant\nTea House\n14/12/26 \(time)"
        try withoutNotifications {
            _ = try PaymentImportService.recordScreen(
                screenText: screen, latitude: 22.3, longitude: 114.1, accuracy: 12,
                now: now, context: context
            )
        }
        let expense = try #require(try context.fetch(FetchDescriptor<CentreExpense>()).first)
        #expect(expense.latitude == (keepsLocation ? 22.3 : nil))
        #expect(expense.longitude == (keepsLocation ? 114.1 : nil))
        #expect(expense.locationAccuracy == (keepsLocation ? 12 : nil))
        #expect(expense.locationCapturedAt == (keepsLocation ? now : nil))
    }

    @Test("Oversized or unreadable screens save nothing")
    func rejects() throws {
        let context = try makeContext()
        let long = try PaymentImportService.recordScreen(
            screenText: String(repeating: "A", count: PaymentImportService.maximumScreenTextLength + 1),
            now: now, context: context
        )
        #expect(long == PaymentImportService.screenTooLong)
        let none = try PaymentImportService.recordScreen(
            screenText: "Home\nBalance HKD 44.00", now: now, context: context
        )
        #expect(none == PaymentImportService.noScreenPayment)
        #expect(try context.fetch(FetchDescriptor<CentreExpense>()).isEmpty)
    }

    private func withoutNotifications<T>(_ body: () throws -> T) rethrows -> T {
        let notifications = PaymentImportService.notifiesPayments
        PaymentImportService.notifiesPayments = false
        defer { PaymentImportService.notifiesPayments = notifications }
        return try body()
    }

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: CentreExpense.self,
            PaymentImportEvent.self,
            PaymentSourceSettings.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        return ModelContext(container)
    }
}
