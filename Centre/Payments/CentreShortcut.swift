import Foundation

// The Shortcut that calls Record Payment in Centre.
// Change the install link here only; every screen reads it from this type.
enum CentreShortcut {
    static let installURLString =
        "https://www.icloud.com/shortcuts/c3dc1aea6345418e848e8c1ff0594f16"

    static var installURL: URL? {
        URL(string: installURLString).flatMap { isValidICloudShortcutURL($0) ? $0 : nil }
    }

    // iCloud link for Centre Screen Pay. Set it when the shared shortcut exists.
    static let screenInstallURLString: String? =
        "https://www.icloud.com/shortcuts/fde6efae4218492d8dd892bcbb42c411"

    static var screenInstallURL: URL? {
        screenInstallURLString
            .flatMap(URL.init(string:))
            .flatMap { isValidICloudShortcutURL($0) ? $0 : nil }
    }

    // Accepts only https://www.icloud.com/shortcuts/<32 lowercase hex characters>.
    static func isValidICloudShortcutURL(_ url: URL) -> Bool {
        let components = url.pathComponents
        guard url.scheme == "https",
              url.host == "www.icloud.com",
              url.query == nil,
              url.fragment == nil,
              components.count == 3,
              components[0] == "/",
              components[1] == "shortcuts" else {
            return false
        }
        let id = components[2]
        return id.count == 32
            && id.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
    }
}

// Records, on this device only, that Record Payment in Centre was called.
// This shows whether a Shortcut has reached Centre; it cannot tell which
// Shortcut called it or whether that Shortcut is configured as intended.
enum ShortcutReceiptStatus {
    static let lastReceivedAtKey = "centre.shortcut.lastReceivedAt"
    static let lastResultKey = "centre.shortcut.lastResult"

    static func recordReceipt(
        result: String,
        at date: Date = Date(),
        defaults: UserDefaults = .standard
    ) {
        defaults.set(date.timeIntervalSince1970, forKey: lastReceivedAtKey)
        defaults.set(result, forKey: lastResultKey)
    }

    static func lastReceivedAt(defaults: UserDefaults = .standard) -> Date? {
        guard defaults.object(forKey: lastReceivedAtKey) != nil else { return nil }
        return Date(timeIntervalSince1970: defaults.double(forKey: lastReceivedAtKey))
    }
}
