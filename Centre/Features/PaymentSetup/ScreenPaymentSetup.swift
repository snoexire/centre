import Foundation

// Apps that don't send a payment notification, so Centre reads their
// "successful" screen instead (Record Payment from Screen, run by
// Back Tap or the Action Button).
nonisolated enum ScreenPaymentApp: String, CaseIterable, Identifiable, Codable, Sendable {
    case alipayHK, wechatPay, payMe, bank

    var id: String { rawValue }

    var name: String {
        switch self {
        case .alipayHK: "AlipayHK"
        case .wechatPay: "WeChat Pay"
        case .payMe: "PayMe"
        case .bank: "Bank transfers (FPS)"
        }
    }

    // Where to double-tap, finishing "double-tap the back of your iPhone …".
    var hint: String {
        switch self {
        case .alipayHK: "on the Payment successful screen"
        case .wechatPay: "on the payment result screen"
        case .payMe: "on the Payment sent screen"
        case .bank: "on the transfer confirmation"
        }
    }

    var symbol: String {
        switch self {
        case .alipayHK: "qrcode"
        case .wechatPay: "bubble.left.and.bubble.right.fill"
        case .payMe: "paperplane.fill"
        case .bank: "building.columns.fill"
        }
    }
}

// Which screen-payment apps were set up, and when. Stored as a comma
// string so @AppStorage can hold it.
nonisolated enum ScreenPaymentSetup {
    static let appsKey = "centre.screenPayment.apps"
    static let setUpAtKey = "centre.screenPayment.setUpAt"

    // Always in allCases order, so the same set gives the same string.
    static func encode(_ apps: Set<ScreenPaymentApp>) -> String {
        ScreenPaymentApp.allCases.filter(apps.contains).map(\.rawValue).joined(separator: ",")
    }

    static func decode(_ string: String) -> Set<ScreenPaymentApp> {
        Set(string.split(separator: ",").compactMap { ScreenPaymentApp(rawValue: String($0)) })
    }

    // "Set up" needs at least one app.
    static func canSetUp(_ apps: Set<ScreenPaymentApp>) -> Bool {
        !apps.isEmpty
    }

    static func apps(in defaults: UserDefaults = .standard) -> Set<ScreenPaymentApp> {
        decode(defaults.string(forKey: appsKey) ?? "")
    }

    static func setUpAt(in defaults: UserDefaults = .standard) -> Date? {
        let interval = defaults.double(forKey: setUpAtKey)
        return interval > 0 ? Date(timeIntervalSince1970: interval) : nil
    }

    static func save(_ apps: Set<ScreenPaymentApp>, at date: Date = .now, to defaults: UserDefaults = .standard) {
        defaults.set(encode(apps), forKey: appsKey)
        defaults.set(date.timeIntervalSince1970, forKey: setUpAtKey)
    }

    // Payment Setup's row: "AlipayHK, WeChat Pay · set up" or "Not set up".
    static func summary(apps: Set<ScreenPaymentApp>, setUpAt: Date?) -> String {
        guard setUpAt != nil, !apps.isEmpty else { return "Not set up" }
        let names = ScreenPaymentApp.allCases.filter(apps.contains).map(\.name)
        return names.joined(separator: ", ") + " \u{00B7} set up"
    }
}
