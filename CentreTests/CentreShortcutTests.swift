import Foundation
import Testing
@testable import Centre

@Suite("Centre Shortcut link")
@MainActor
struct CentreShortcutTests {
    @Test("The install link constant is a valid iCloud Shortcuts URL")
    func installLinkIsValid() throws {
        let url = try #require(CentreShortcut.installURL)
        #expect(CentreShortcut.isValidICloudShortcutURL(url))
        #expect(url.absoluteString == CentreShortcut.installURLString)
        #expect(url.absoluteString == "https://www.icloud.com/shortcuts/c3dc1aea6345418e848e8c1ff0594f16")
    }

    @Test("The validator rejects links that are not iCloud Shortcuts links", arguments: [
        "http://www.icloud.com/shortcuts/c3dc1aea6345418e848e8c1ff0594f16",
        "https://icloud.com.example.com/shortcuts/c3dc1aea6345418e848e8c1ff0594f16",
        "https://www.icloud.com/photos/c3dc1aea6345418e848e8c1ff0594f16",
        "https://www.icloud.com/shortcuts/c3dc1aea",
        "https://www.icloud.com/shortcuts/C3DC1AEA6345418E848E8C1FF0594F16",
        "https://www.icloud.com/shortcuts/c3dc1aea6345418e848e8c1ff0594f16?x=1",
        "shortcuts://import-shortcut?url=x"
    ])
    func invalidLinks(_ string: String) throws {
        let url = try #require(URL(string: string))
        #expect(!CentreShortcut.isValidICloudShortcutURL(url))
    }

    @Test("Setup status reports nothing until a receipt is recorded")
    func receiptStatus() throws {
        let suiteName = "CentreShortcutTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(ShortcutReceiptStatus.lastReceivedAt(defaults: defaults) == nil)

        let date = Date(timeIntervalSince1970: 1_800_000_000)
        ShortcutReceiptStatus.recordReceipt(result: "Payment saved in Centre.", at: date, defaults: defaults)

        #expect(ShortcutReceiptStatus.lastReceivedAt(defaults: defaults) == date)
        #expect(defaults.string(forKey: ShortcutReceiptStatus.lastResultKey) == "Payment saved in Centre.")
    }
}
