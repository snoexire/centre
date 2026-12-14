import Foundation

// Three matching answers confirm a merchant's place. Each different answer
// costs it one vote. Keep filling it in until it reaches zero, but only
// report answers that still have at least three votes.
enum LearnedMerchants {
    static let key = "centre.learnedMerchants"
    static let maximumCount = 300
    nonisolated static let confirmationsNeeded = 3

    static var defaults: UserDefaults = .standard

    private nonisolated struct Entry: Codable {
        let name: String
        let group: String
        let service: String
        var count = 1
        var confirmed = false
        var sentAt: Date?

        init(name: String, group: String, service: String) {
            self.name = name
            self.group = group
            self.service = service
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            name = try values.decode(String.self, forKey: .name)
            group = try values.decode(String.self, forKey: .group)
            service = try values.decode(String.self, forKey: .service)
            sentAt = try values.decodeIfPresent(Date.self, forKey: .sentAt)
            // Before counting, every saved choice was already used for auto-fill.
            count = try values.decodeIfPresent(Int.self, forKey: .count) ?? confirmationsNeeded
            let wasConfirmed = try values.decodeIfPresent(Bool.self, forKey: .confirmed)
            confirmed = count >= confirmationsNeeded || wasConfirmed == true
        }

        var readyToSend: Bool { sentAt == nil && count >= confirmationsNeeded }
    }

    nonisolated struct Learned: Equatable {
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
              let entry = bestAnswer(for: name),
              let group = CentrePlaceGroup(rawValue: entry.group),
              let service = CentrePlaceService(rawValue: entry.service) else {
            return nil
        }
        return (group, service)
    }

    // Entries are ordered by last choice, so a later answer wins a tie.
    private static func bestAnswer(for name: String) -> Entry? {
        var best: Entry?
        for entry in loadEntries() where entry.name == name && entry.confirmed {
            if entry.count >= (best?.count ?? 1) {
                best = entry
            }
        }
        return best
    }

    static func remember(
        merchant: String,
        group: CentrePlaceGroup,
        service: CentrePlaceService
    ) {
        guard let name = normalizedName(merchant) else { return }
        var entries = loadEntries()
        var answer = Entry(name: name, group: group.rawValue, service: service.rawValue)
        if let index = entries.firstIndex(where: {
            $0.name == name && $0.group == answer.group && $0.service == answer.service
        }) {
            answer = entries.remove(at: index)
            answer.count += 1
            if answer.count >= confirmationsNeeded { answer.confirmed = true }
        }

        for index in entries.indices where entries[index].name == name {
            entries[index].count -= 1
        }
        entries.removeAll { $0.count <= 0 }
        entries.append(answer)
        save(entries)
    }

    static var unsent: [Learned] {
        loadEntries().compactMap { entry in
            guard entry.readyToSend,
                  let group = CentrePlaceGroup(rawValue: entry.group),
                  let service = CentrePlaceService(rawValue: entry.service) else {
                return nil
            }
            return Learned(name: entry.name, group: group, service: service)
        }
    }

    static func markSent(_ sent: [Learned], at date: Date = Date()) {
        let names = Set(sent.map(\.name))
        save(loadEntries().map { entry in
            var entry = entry
            if names.contains(entry.name), entry.readyToSend { entry.sentAt = date }
            return entry
        })
    }

    private static func save(_ entries: [Entry]) {
        var entries = entries
        // The first minimum is the oldest among the weakest answers.
        while entries.count > maximumCount,
              let index = entries.indices.min(by: { entries[$0].count < entries[$1].count }) {
            entries.remove(at: index)
        }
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
