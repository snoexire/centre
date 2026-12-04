import Foundation

// Opt-in sharing of places the user taught Centre. Nothing is sent
// automatically: the user reviews the list and sends it by email.
// Only shop names, colleges, place types and learned vending machine
// spots are included; never amounts, dates, cards or personal details.
enum PlaceSharing {
    static let askKey = "centre.sharing.askToShare"
    static let snoozeKey = "centre.sharing.askAfterCount"

    // Ask once this many unshared places have been learned.
    static let promptEvery = 5

    static var defaults: UserDefaults = .standard

    static var merchants: [LearnedMerchants.Learned] { LearnedMerchants.unshared }
    static var vendingMachines: [CentrePlace] { LearnedVendingMachines.unshared }
    static var count: Int { merchants.count + vendingMachines.count }

    static var asksToShare: Bool {
        defaults.object(forKey: askKey) as? Bool ?? true
    }

    static var shouldAsk: Bool {
        asksToShare && count >= max(promptEvery, defaults.integer(forKey: snoozeKey))
    }

    // "Not now": ask again after five more new places.
    static func snooze() {
        defaults.set(count + promptEvery, forKey: snoozeKey)
    }

    static func markAllShared() {
        LearnedMerchants.markShared(merchants)
        LearnedVendingMachines.markShared(vendingMachines)
        defaults.removeObject(forKey: snoozeKey)
    }

    // MARK: - Email

    static let subject = "New places for Centre"
    static let startMarker = "--- centre-places v1 ---"
    static let endMarker = "--- end ---"

    struct Report: Codable, Equatable {
        struct Merchant: Codable, Equatable {
            let merchant: String
            let college: String
            let type: String
        }
        struct VendingMachine: Codable, Equatable {
            let college: String
            let latitude: Double
            let longitude: Double
        }
        let appVersion: String
        let merchants: [Merchant]
        let vendingMachines: [VendingMachine]
    }

    static func report(appVersion: String) -> Report {
        Report(
            appVersion: appVersion,
            merchants: merchants.map {
                .init(merchant: $0.name, college: $0.group.rawValue, type: $0.service.rawValue)
            },
            vendingMachines: vendingMachines.map {
                // About 1 m precision is plenty to find a machine.
                .init(
                    college: $0.group.rawValue,
                    latitude: (($0.latitude * 100_000).rounded()) / 100_000,
                    longitude: (($0.longitude * 100_000).rounded()) / 100_000
                )
            }
        )
    }

    // Readable lines for the user, then the same data for the merge script.
    static func emailBody(appVersion: String) -> String {
        let report = report(appVersion: appVersion)
        var lines = ["Places I taught Centre:", ""]
        lines += report.merchants.map { "• \($0.merchant) → \($0.college) \($0.type)" }
        lines += report.vendingMachines.map { "• Vending machine at \($0.college)" }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let json = (try? encoder.encode(report)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"

        lines += ["", startMarker, json, endMarker]
        return lines.joined(separator: "\n")
    }

    static func mailtoURL(appVersion: String) -> URL? {
        // "&", "=" and "+" must be escaped too, or a shop name like
        // "Paper & Coffee" would cut the email body short.
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#")
        func encode(_ text: String) -> String {
            text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        }
        return URL(
            string: "mailto:\(CentreContact.email)"
                + "?subject=\(encode(subject))"
                + "&body=\(encode(emailBody(appVersion: appVersion)))"
        )
    }
}
