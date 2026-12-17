import Foundation
import Testing
@testable import Centre

@Suite("Screen payment setup")
struct ScreenPaymentSetupTests {
    private func withDefaults(_ test: (UserDefaults) throws -> Void) rethrows {
        let suite = "ScreenPaymentSetupTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try test(defaults)
    }

    @Test("The chosen apps and date are saved and read back")
    func roundTrip() {
        withDefaults { defaults in
            #expect(ScreenPaymentSetup.apps(in: defaults).isEmpty)
            #expect(ScreenPaymentSetup.setUpAt(in: defaults) == nil)

            let date = Date(timeIntervalSince1970: 1_800_000_000)
            ScreenPaymentSetup.save([.wechatPay, .alipayHK], at: date, to: defaults)

            #expect(ScreenPaymentSetup.apps(in: defaults) == [.alipayHK, .wechatPay])
            #expect(ScreenPaymentSetup.setUpAt(in: defaults) == date)
            #expect(defaults.string(forKey: ScreenPaymentSetup.appsKey) == "alipayHK,wechatPay")
        }
    }

    @Test("Unknown names in the stored string are ignored")
    func decodeIgnoresJunk() {
        #expect(ScreenPaymentSetup.decode("payMe,octopus,,bank") == [.payMe, .bank])
        #expect(ScreenPaymentSetup.decode("").isEmpty)
    }

    @Test("Set up needs at least one app")
    func setUpNeedsAnApp() {
        #expect(!ScreenPaymentSetup.canSetUp([]))
        #expect(ScreenPaymentSetup.canSetUp([.bank]))
    }

    @Test("Payment Setup's row says which apps are set up")
    func summary() {
        #expect(ScreenPaymentSetup.summary(apps: [], setUpAt: nil) == "Not set up")
        #expect(ScreenPaymentSetup.summary(apps: [.alipayHK], setUpAt: nil) == "Not set up")
        #expect(ScreenPaymentSetup.summary(apps: [.wechatPay, .alipayHK], setUpAt: .now)
            == "AlipayHK, WeChat Pay \u{00B7} set up")
    }

    @Test("The Screen Pay install link must be an iCloud shortcut link")
    func screenInstallURLValidation() {
        let valid = URL(string: "https://www.icloud.com/shortcuts/0123456789abcdef0123456789abcdef")!
        #expect(CentreShortcut.isValidICloudShortcutURL(valid))
        for bad in [
            "https://www.icloud.com/shortcuts/123",
            "http://www.icloud.com/shortcuts/0123456789abcdef0123456789abcdef",
            "https://example.com/shortcuts/0123456789abcdef0123456789abcdef"
        ] {
            #expect(!CentreShortcut.isValidICloudShortcutURL(URL(string: bad)!))
        }
        if CentreShortcut.screenInstallURLString == nil {
            #expect(CentreShortcut.screenInstallURL == nil)
        } else {
            #expect(CentreShortcut.screenInstallURL != nil)
        }
    }
}
