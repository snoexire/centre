import Foundation

// Card merchants the user has placed themselves, kept on this device only.
// Classifying a card payment as, say, New Asia Canteen remembers its
// merchant, so later payments from it are logged there automatically.
enum LearnedMerchants {
    static let key = "centre.learnedMerchants"
    static let maximumCount = 300

    static var defaults: UserDefaults = .standard

    private struct Entry: Codable {
        let name: String
        let group: String
        let service: String
        // Set once the user has shared it; a changed choice is shared again.
        var sharedAt: Date?
    }

    struct Learned: Equatable {
        let name: String
        let group: CentrePlaceGroup
        let service: CentrePlaceService
    }

    // "KPayHKG*SOCIAL CORNER, Ma Liu Shui, Sha Tin" → "SOCIAL CORNER":
    // drops the payment processor prefix and the address after the comma.
    static func normalizedName(_ merchant: String) -> String? {
        var text = Substring(merchant.uppercased())
        if let comma = text.firstIndex(of: ",") {
            text = text[..<comma]
        }
        if let star = text.lastIndex(of: "*") {
            text = text[text.index(after: star)...]
        }
        let name = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return name.count >= 3 ? name : nil
    }

    static func place(
        for merchant: String
    ) -> (group: CentrePlaceGroup, service: CentrePlaceService)? {
        guard let name = normalizedName(merchant),
              let entry = loadEntries().last(where: { $0.name == name }),
              let group = CentrePlaceGroup(rawValue: entry.group),
              let service = CentrePlaceService(rawValue: entry.service) else {
            return nil
        }
        return (group, service)
    }

    // A later choice for the same merchant replaces the earlier one.
    static func remember(
        merchant: String,
        group: CentrePlaceGroup,
        service: CentrePlaceService
    ) {
        guard let name = normalizedName(merchant) else { return }
        var entries = loadEntries().filter { $0.name != name }
        entries.append(Entry(name: name, group: group.rawValue, service: service.rawValue))
        save(Array(entries.suffix(maximumCount)))
    }

    static var unshared: [Learned] {
        loadEntries().compactMap { entry in
            guard entry.sharedAt == nil,
                  let group = CentrePlaceGroup(rawValue: entry.group),
                  let service = CentrePlaceService(rawValue: entry.service) else {
                return nil
            }
            return Learned(name: entry.name, group: group, service: service)
        }
    }

    static func markShared(_ shared: [Learned], at date: Date = Date()) {
        let names = Set(shared.map(\.name))
        save(loadEntries().map { entry in
            var entry = entry
            if names.contains(entry.name), entry.sharedAt == nil {
                entry.sharedAt = date
            }
            return entry
        })
    }

    private static func save(_ entries: [Entry]) {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: key)
        }
    }

    static func forgetAll() {
        defaults.removeObject(forKey: key)
    }

    private static func loadEntries() -> [Entry] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }
}
